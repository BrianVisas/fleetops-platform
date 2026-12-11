# The smoke test image (ADR-0012): the pytest-bdd suite, its shared feature
# files and smoke/smoke.py, run as a Kubernetes Job after every sync. Built
# from tests/acceptance so that it gets the features one level above the suite.
#
# Alpine with its own Python, like the other images are Alpine: one base OS to
# patch and scan. Named "runtime" because CI rebuilds that stage on every run
# (EL-030); it is the only stage.
FROM alpine:3.24 AS runtime

RUN apk upgrade --no-cache \
 && apk add --no-cache python3 py3-pip

WORKDIR /smoke

# The suite's own pinned requirements. Alpine marks its Python as managed by
# apk, so pip needs the flag to install next to it; nothing else in the image
# uses Python.
COPY pytest-bdd/requirements.txt pytest-bdd/requirements.txt
RUN pip install --no-cache-dir --break-system-packages -r pytest-bdd/requirements.txt

COPY features/ features/
COPY pytest-bdd/ pytest-bdd/
COPY smoke/ smoke/

RUN adduser -S -u 10001 fleetops
USER 10001

# No .pyc files: the Job runs with a read-only root filesystem.
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

ENTRYPOINT ["python3", "/smoke/smoke/smoke.py"]
