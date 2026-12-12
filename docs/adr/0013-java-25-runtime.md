# ADR-0013: Java 25 as the runtime and build JDK, Java 21 bytecode for now

- Status: accepted
- Date: 2026-12-12

## Context

fleet-api and the Java test suites have run on Java 21, the LTS release
current when Phase 1 started. Java 25 is the LTS release after it, and
Spring Boot 4.2, Maven 3.10 and the test libraries all run on it. The
Playwright Java image already brings JDK 25, so one Java suite ran on 25
while everything else ran on 21.

A Java upgrade is two changes that are easy to make at once:

- **The runtime and the build JDK**: which JVM runs the code, and which JDK
  compiles it. It changes the builder and runtime images, the JDK in CI and on
  the Mac, and how the JVM behaves (garbage collection, memory, startup).
- **The language level**: `java.version` and `maven.compiler.release`, which
  decide which Java the bytecode needs and which language features the code may
  use. Code written for 25 no longer runs on 21.

`.github/dependabot.yml` ignores JDK majors on purpose: such a move is decided
here, not merged as a routine bump.

## Options considered

1. **Stay on 21.** It is still supported for years, so nothing forces a move.
   But the gap only grows, and the move would land in Phase 6, when fleet-api
   first runs in the cloud.
2. **Everything to 25 at once**: images, JDKs and `java.version`. One pull
   request, but if something breaks, it is not clear whether the JVM or the new
   bytecode level caused it, and a rollback of the runtime alone is no longer
   possible once the code uses Java 25 features.
3. **The runtime and the build JDK to 25 now, the language level later.** The
   bytecode stays at 21, so the same jar runs on both JVMs, and a rollback is
   a revert of the image and JDK change.

## Decision

Option 3, in two steps, by the same rule as configuration moves
(`docs/WORKFLOW.md`, EL-036):

- **Now:**
  - fleet-api builds on `eclipse-temurin:25-jdk` and runs on
    `eclipse-temurin:25-jre`;
  - CI sets up JDK 25 for fleet-api, for the Maven home of the image build
    and for the Cucumber suite;
  - the Mac's Brewfile installs `temurin@25`;
  - `java.version` and `maven.compiler.release` stay at 21. The Dependabot
    rule that ignores JDK majors stays, now for the 25 images.
- **Later, in its own pull request:** `java.version` and
  `maven.compiler.release` to 25, when there is a reason to use what the newer
  language level offers.

## Consequences

- One JDK everywhere: CI, the images, the Playwright image and the Mac.
- The jar is Java 21 bytecode, so it would still run on a Java 21 JVM. That is
  what keeps the rollback to a revert.
- Language features after Java 21 cannot be used until the second step.
- Java 25 offers compact object headers (`-XX:+UseCompactObjectHeaders`),
  which make every object smaller. On a laptop with an 8 GiB budget that is
  worth measuring later, as a separate change with numbers. This decision does
  not turn it on.
- The first CI run after the merge builds fleet-api's image from the new base,
  without cache, and the image scan reads a new base image.
