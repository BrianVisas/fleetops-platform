"""The post-deployment smoke test (ADR-0012).

Runs inside the environment it tests, as a Kubernetes Job, after Argo CD has
synced it. In three steps, and the first failure ends the run:

1. Wait until every deployment runs the expected images and has finished
   rolling out. Argo CD syncs each service as its own application, so the Job
   can start while the others are still rolling; testing then would test a mix
   of old and new.
2. The dashboard answers, and its nginx proxies the API to fleet-api.
3. The acceptance scenarios tagged @smoke, with the pytest-bdd suite.

Settings, from the Job's environment:

  NAMESPACE        the namespace to watch (the Job's own)
  DEPLOYMENTS      space-separated deployment names
  EXPECTED_TAG     the image tag they must run, e.g. sha-bd34bd6; empty skips
                   the check (CI installs with the tag "ci")
  TIMEOUT_SECONDS  how long to wait for step 1
  FLEET_API_URL, TELEMETRY_URL, WEB_UI_URL   the services, inside the cluster
"""
import os
import re
import subprocess
import sys
import time

import requests

# Overridable only so that the script can be tested outside a cluster.
API = os.environ.get("KUBERNETES_API", "https://kubernetes.default.svc")
ACCOUNT = os.environ.get("SERVICE_ACCOUNT_DIR", "/var/run/secrets/kubernetes.io/serviceaccount")


def log(message):
    print(f"{time.strftime('%H:%M:%S')} {message}", flush=True)


def rollout_state(session, namespace, name, tag):
    """None when the deployment is rolled out with the expected image, else why not."""
    response = session.get(f"{API}/apis/apps/v1/namespaces/{namespace}/deployments/{name}", timeout=10)
    if response.status_code != 200:
        return f"cannot read it ({response.status_code})"
    deployment = response.json()
    if tag:
        # name:tag or name:tag@sha256:..., and nothing longer, so sha-bd34bd6
        # does not also match sha-bd34bd6x.
        pinned = re.compile(rf":{re.escape(tag)}(@|$)")
        for container in deployment["spec"]["template"]["spec"]["containers"]:
            if not pinned.search(container["image"]):
                return f"runs {container['image']}, not {tag}"
    wanted = deployment["spec"].get("replicas", 1)
    status = deployment.get("status", {})
    if status.get("observedGeneration", 0) < deployment["metadata"]["generation"]:
        return "change not seen by the controller yet"
    for field in ("updatedReplicas", "readyReplicas", "availableReplicas"):
        if status.get(field, 0) < wanted:
            return f"{field} {status.get(field, 0)} of {wanted}"
    if status.get("replicas", 0) > wanted:
        return "old pods still running"
    return None


def wait_for_rollout():
    namespace = os.environ["NAMESPACE"]
    names = os.environ["DEPLOYMENTS"].split()
    tag = os.environ.get("EXPECTED_TAG", "")
    deadline = time.monotonic() + int(os.environ.get("TIMEOUT_SECONDS", "600"))

    session = requests.Session()
    with open(f"{ACCOUNT}/token", encoding="utf-8") as token:
        session.headers["Authorization"] = f"Bearer {token.read().strip()}"
    session.verify = f"{ACCOUNT}/ca.crt" if API.startswith("https") else True

    log(f"waiting for {', '.join(names)} in {namespace}" + (f" to run {tag}" if tag else ""))
    last = {}
    while True:
        waiting = {name: state for name in names if (state := rollout_state(session, namespace, name, tag))}
        for name, state in waiting.items():
            if last.get(name) != state:
                log(f"  {name}: {state}")
        if not waiting:
            log("all rolled out")
            return True
        if time.monotonic() > deadline:
            log("timed out; still waiting for " + ", ".join(waiting))
            return False
        last = waiting
        time.sleep(5)


def check_dashboard():
    url = os.environ["WEB_UI_URL"].rstrip("/")
    page = requests.get(f"{url}/", timeout=10)
    if page.status_code != 200 or "<title>FleetOps</title>" not in page.text:
        log(f"dashboard: {url}/ answered {page.status_code} without the FleetOps page")
        return False
    api = requests.get(f"{url}/api/v1/vehicles", params={"size": 1}, timeout=10)
    if api.status_code != 200 or '"content"' not in api.text:
        log(f"dashboard: {url}/api/v1/vehicles answered {api.status_code}: {api.text[:200]}")
        return False
    log("dashboard: the page loads, and the API answers through it")
    return True


def run_scenarios():
    log("scenarios tagged @smoke:")
    suite = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "pytest-bdd")
    return subprocess.call([sys.executable, "-m", "pytest", "-m", "smoke", "-rA", "--no-header"], cwd=suite) == 0


def main():
    for step in (wait_for_rollout, check_dashboard, run_scenarios):
        if not step():
            log(f"SMOKE TEST FAILED in {step.__name__}")
            return 1
    log("SMOKE TEST PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
