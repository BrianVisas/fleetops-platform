//go:build contract

package main

// Consumer side of the vehicle-sim -> fleet-api contract (Phase 5, Pact candidate).
//
// Each interaction runs the real client code against a Pact mock server. When
// the test passes, Pact writes what the client sent and what it relied on into
// pacts/vehicle-sim-fleet-api.json. The provider job replays that file against
// a running fleet-api. Only the fields the client reads are in the contract, so
// fleet-api stays free to add or change anything else.
//
// Run it with: go test -tags=contract -run TestFleetAPIContract .
// It needs the Pact FFI library (pact-go install) and CGO, which is why it sits
// behind a build tag and the normal unit-test run never compiles it.

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/pact-foundation/pact-go/v2/consumer"
	"github.com/pact-foundation/pact-go/v2/matchers"
)

const (
	contractVIN       = "SMCNTRACT00000001"
	contractVehicleID = "3f2a9c1e-5b7d-4e8a-9c21-7d4e5f6a8b90"
	contractVersion   = "2.1.0"
	contractChecksum  = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	contractSize      = 1048576

	uuidPattern = `^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`
	jsonPattern = `^application/json(;.*)?$`
)

// Provider states. fleet-api has a handler with exactly the same text for each.
const (
	stateNoVehicle       = "no vehicle with VIN " + contractVIN + " exists"
	stateNoUpdate        = "vehicle " + contractVehicleID + " exists with no update assigned"
	stateUpdateAssigned  = "vehicle " + contractVehicleID + " has update " + contractVersion + " assigned"
	stateUpdateInstalled = "vehicle " + contractVehicleID + " is installing update " + contractVersion
)

func TestFleetAPIContract(t *testing.T) {
	pactDir, err := filepath.Abs("pacts")
	if err != nil {
		t.Fatal(err)
	}
	// Pact merges into an existing file, so a stale interaction from an earlier
	// local run would otherwise end up in the contract.
	if err := os.RemoveAll(pactDir); err != nil {
		t.Fatal(err)
	}

	pact, err := consumer.NewV4Pact(consumer.MockHTTPProviderConfig{
		Consumer: "vehicle-sim",
		Provider: "fleet-api",
		PactDir:  pactDir,
	})
	if err != nil {
		t.Fatalf("creating the mock provider: %v", err)
	}

	jsonType := matchers.Term("application/json", jsonPattern)

	t.Run("register", func(t *testing.T) {
		err := pact.
			AddInteraction().
			Given(stateNoVehicle).
			UponReceiving("a vehicle registers itself").
			WithRequest("POST", "/api/v1/vehicles", func(b *consumer.V4RequestBuilder) {
				b.Header("Content-Type", jsonType)
				b.JSONBody(map[string]any{
					"vin":       contractVIN,
					"model":     "Model-C",
					"swVersion": "1.0.0",
				})
			}).
			WillRespondWith(201, func(b *consumer.V4ResponseBuilder) {
				b.Header("Content-Type", jsonType)
				b.JSONBody(map[string]any{
					"id": matchers.Term(contractVehicleID, uuidPattern),
				})
			}).
			ExecuteTest(t, func(config consumer.MockServerConfig) error {
				id, err := contractClient(config).register(context.Background(), contractVIN, "Model-C", "1.0.0")
				if err != nil {
					return err
				}
				if id != contractVehicleID {
					return fmt.Errorf("register returned id %q", id)
				}
				return nil
			})
		if err != nil {
			t.Fatal(err)
		}
	})

	t.Run("no update assigned", func(t *testing.T) {
		err := pact.
			AddInteraction().
			Given(stateNoUpdate).
			UponReceiving("a vehicle with nothing to install asks for its update").
			WithRequest("GET", "/api/v1/vehicles/"+contractVehicleID+"/update").
			WillRespondWith(204).
			ExecuteTest(t, func(config consumer.MockServerConfig) error {
				_, found, err := contractClient(config).assignedUpdate(context.Background(), contractVehicleID)
				if err != nil {
					return err
				}
				if found {
					return fmt.Errorf("a 204 was read as an assigned update")
				}
				return nil
			})
		if err != nil {
			t.Fatal(err)
		}
	})

	t.Run("update assigned", func(t *testing.T) {
		err := pact.
			AddInteraction().
			Given(stateUpdateAssigned).
			UponReceiving("a vehicle with an update waiting asks for it").
			WithRequest("GET", "/api/v1/vehicles/"+contractVehicleID+"/update").
			WillRespondWith(200, func(b *consumer.V4ResponseBuilder) {
				b.Header("Content-Type", jsonType)
				b.JSONBody(map[string]any{
					"version":   matchers.Like(contractVersion),
					"checksum":  matchers.Like(contractChecksum),
					"sizeBytes": matchers.Like(contractSize),
				})
			}).
			ExecuteTest(t, func(config consumer.MockServerConfig) error {
				update, found, err := contractClient(config).assignedUpdate(context.Background(), contractVehicleID)
				if err != nil {
					return err
				}
				if !found {
					return fmt.Errorf("a 200 was read as no update")
				}
				if update.Version != contractVersion || update.Checksum != contractChecksum || update.SizeBytes != contractSize {
					return fmt.Errorf("decoded the wrong update: %+v", update)
				}
				return nil
			})
		if err != nil {
			t.Fatal(err)
		}
	})

	t.Run("report result", func(t *testing.T) {
		err := pact.
			AddInteraction().
			Given(stateUpdateInstalled).
			UponReceiving("a vehicle reports a successful installation").
			WithRequest("POST", "/api/v1/vehicles/"+contractVehicleID+"/update/result", func(b *consumer.V4RequestBuilder) {
				b.Header("Content-Type", jsonType)
				b.JSONBody(map[string]any{
					"version": contractVersion,
					"success": true,
				})
			}).
			WillRespondWith(202).
			ExecuteTest(t, func(config consumer.MockServerConfig) error {
				return contractClient(config).reportResult(context.Background(), contractVehicleID, contractVersion, true)
			})
		if err != nil {
			t.Fatal(err)
		}
	})
}

// contractClient points the real client at the mock server. The ingest URL is
// never called in these interactions.
func contractClient(config consumer.MockServerConfig) *client {
	apiURL := fmt.Sprintf("http://%s:%d", config.Host, config.Port)
	return newClient(apiURL, "http://ingest.invalid", 5*time.Second)
}
