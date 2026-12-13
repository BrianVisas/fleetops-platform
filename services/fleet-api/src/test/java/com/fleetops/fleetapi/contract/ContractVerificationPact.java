package com.fleetops.fleetapi.contract;

import au.com.dius.pact.provider.junit5.HttpTestTarget;
import au.com.dius.pact.provider.junit5.PactVerificationContext;
import au.com.dius.pact.provider.junit5.PactVerificationInvocationContextProvider;
import au.com.dius.pact.provider.junitsupport.Provider;
import au.com.dius.pact.provider.junitsupport.State;
import au.com.dius.pact.provider.junitsupport.loader.PactFolder;
import com.fleetops.fleetapi.release.ReleaseService;
import com.fleetops.fleetapi.release.SoftwareRelease;
import com.fleetops.fleetapi.release.dto.CreateReleaseRequest;
import com.fleetops.fleetapi.rollout.RolloutService;
import com.fleetops.fleetapi.rollout.UpdateService;
import com.fleetops.fleetapi.rollout.dto.CreateRolloutRequest;
import com.fleetops.fleetapi.support.PostgresIT;
import com.fleetops.fleetapi.vehicle.Vehicle;
import com.fleetops.fleetapi.vehicle.VehicleRepository;
import java.time.OffsetDateTime;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.TestTemplate;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;

/**
 * Provider side of the vehicle-sim -> fleet-api contract (Phase 5, Pact candidate).
 *
 * Replays every interaction in target/pacts against the real application on a
 * random port, backed by the same Testcontainers Postgres as the other
 * integration tests. The pact file is not committed: the contracts workflow's
 * consumer job writes it and this job downloads it, so the two sides always
 * check the same version of the contract.
 *
 * The name ends in Pact, not IT, on purpose: the normal failsafe run would find
 * no pact file and fail. The contracts workflow selects it with -Dit.test.
 *
 * Order per interaction: PostgresIT empties the database (@BeforeEach), the
 * target is set, then Pact calls the @State handler, then sends the request.
 * Every handler therefore starts from an empty database. The state texts must
 * match the consumer's Given(...) strings exactly.
 */
@Provider("fleet-api")
@PactFolder("target/pacts")
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
public class ContractVerificationPact extends PostgresIT {

    private static final UUID VEHICLE_ID = UUID.fromString("3f2a9c1e-5b7d-4e8a-9c21-7d4e5f6a8b90");
    private static final String MODEL = "Model-C";
    private static final String VERSION = "2.1.0";
    private static final String CHECKSUM = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";

    // Read as a property rather than through @LocalServerPort, whose package
    // moved in Spring Boot 4.
    @Value("${local.server.port}")
    private int port;

    @Autowired
    private VehicleRepository vehicles;

    @Autowired
    private ReleaseService releases;

    @Autowired
    private RolloutService rollouts;

    @Autowired
    private UpdateService updates;

    @BeforeEach
    void pointPactAtTheApplication(PactVerificationContext context) {
        context.setTarget(new HttpTestTarget("localhost", port));
    }

    @TestTemplate
    @ExtendWith(PactVerificationInvocationContextProvider.class)
    void verifyInteraction(PactVerificationContext context) {
        context.verifyInteraction();
    }

    @State("no vehicle with VIN SMCNTRACT00000001 exists")
    public void noVehicle() {
        // Nothing to do: the database is already empty.
    }

    @State("vehicle 3f2a9c1e-5b7d-4e8a-9c21-7d4e5f6a8b90 exists with no update assigned")
    public void vehicleWithNoUpdate() {
        saveVehicle();
    }

    @State("vehicle 3f2a9c1e-5b7d-4e8a-9c21-7d4e5f6a8b90 has update 2.1.0 assigned")
    public void vehicleWithUpdateAssigned() {
        saveVehicle();
        assignUpdate();
    }

    @State("vehicle 3f2a9c1e-5b7d-4e8a-9c21-7d4e5f6a8b90 is installing update 2.1.0")
    public void vehicleInstallingUpdate() {
        saveVehicle();
        assignUpdate();
        // The same call the vehicle's GET makes: moves the target to INSTALLING.
        updates.claimUpdate(VEHICLE_ID);
    }

    private void saveVehicle() {
        vehicles.save(new Vehicle(VEHICLE_ID, "SMCNTRACT00000002", MODEL, "1.0.0", OffsetDateTime.now()));
    }

    /** Publishes the release and starts a rollout to every eligible vehicle. */
    private void assignUpdate() {
        SoftwareRelease release = releases.publish(new CreateReleaseRequest(VERSION, MODEL, CHECKSUM, 1_048_576L));
        rollouts.create(new CreateRolloutRequest(release.getId(), 100));
    }
}
