# One entry point for the whole repo.
COMPOSE := docker compose -f deploy/compose/docker-compose.yml

.PHONY: help build test up down logs sim ps clean fmt cluster-up cluster-deploy cluster-down cluster-status gitops-bootstrap gitops-status promote github-rulesets

help:
	@echo "make build   - build every service image"
	@echo "make test    - run all unit tests (no database needed)"
	@echo "make up      - start db, fleet-api, telemetry-ingest and web-ui"
	@echo "make sim     - add the vehicle simulator to a running stack"
	@echo "make logs    - follow logs of the running stack"
	@echo "make ps      - show container status"
	@echo "make down    - stop the stack (keeps the database volume)"
	@echo "make clean   - stop the stack and delete the database volume"
	@echo "make fmt     - format Go code"
	@echo
	@echo "make cluster-up     - create the local kind cluster with Envoy Gateway and CloudNativePG (infra/local)"
	@echo "make cluster-deploy - build this checkout and install it into the cluster's dev environment (SIM=1 adds vehicle-sim)"
	@echo "make cluster-status - show nodes, pods and the gateway"
	@echo "make cluster-down   - delete the local kind cluster"
	@echo
	@echo "make gitops-bootstrap - once per cluster: Argo CD runs everything from deploy/gitops (ADR-0010)"
	@echo "make gitops-status    - the Argo CD applications, synced and healthy or not"
	@echo "make promote FROM=dev TO=staging - open the pull request that gives TO the images FROM runs (ADR-0011)"
	@echo
	@echo "make github-rulesets - apply infra/github/ruleset-*.json to the GitHub repository"

build:
	$(COMPOSE) build

test:
	cd services/fleet-api && ./mvnw -q test
	cd services/telemetry-ingest && go test ./...
	cd services/vehicle-sim && go test ./...

up:
	$(COMPOSE) up -d --build --wait
	@echo
	@echo "fleet-api        http://localhost:8080/actuator/health"
	@echo "telemetry-ingest http://localhost:8081/healthz"
	@echo "web-ui           http://localhost:3000"

sim:
	$(COMPOSE) --profile sim up -d --build vehicle-sim
	$(COMPOSE) logs -f vehicle-sim

logs:
	$(COMPOSE) logs -f

ps:
	$(COMPOSE) ps

down:
	$(COMPOSE) --profile sim down

clean:
	$(COMPOSE) --profile sim down -v

fmt:
	cd services/telemetry-ingest && gofmt -w *.go
	cd services/vehicle-sim && gofmt -w *.go

# Local Kubernetes (Phase 4). The Compose stack and the cluster each need a few
# GiB; stop one (make down) before starting the other on an 8 GiB Mac.
cluster-up:
	infra/local/cluster-up.sh

cluster-deploy:
	infra/local/install-fleetops.sh

cluster-status:
	kubectl get nodes
	kubectl get pods -A
	kubectl get gateway -A
	kubectl get cluster.postgresql.cnpg.io -A

cluster-down:
	infra/local/cluster-down.sh

# GitOps (Phase 4 package 4). After this, nothing is installed by hand: Argo CD
# syncs the cluster with main.
gitops-bootstrap:
	infra/local/gitops-bootstrap.sh

# OPERATION is the last sync's result: a failed smoke test shows there as
# Failed while the application is still Synced and Healthy (ADR-0012).
# REVISION is a commit, a chart version or, for a chart from an OCI registry
# (Envoy Gateway), a digest, shown without its sha256: prefix. Applications with
# one source report it in .status.sync.revision, those with several (the
# services, the smoke test) in .status.sync.revisions; one of the two is always
# empty, so printing both shows whichever there is.
gitops-status:
	@printf '%-30s %-10s %-12s %-10s %s\n' NAME SYNC HEALTH OPERATION REVISION
	@kubectl get applications -n argocd -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.sync.status}{"\t"}{.status.health.status}{"\t"}{.status.operationState.phase}{"\t"}{.status.sync.revision}{.status.sync.revisions[0]}{"\n"}{end}' \
		| awk -F'\t' '{ rev = $$5; sub(/^sha256:/, "", rev); printf "%-30s %-10s %-12s %-10s %.7s\n", $$1, $$2, $$3, $$4, rev }'

# Promotion (Phase 4 package 5): a pull request that copies one environment's
# pinned images to the next. dev itself is moved by CI after every merge.
FROM ?= dev
TO ?= staging
promote:
	deploy/gitops/promote.sh $(FROM) $(TO)

# Repository settings kept as code: main cannot be deleted or force-pushed.
github-rulesets:
	infra/github/apply-rulesets.sh
