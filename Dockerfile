FROM eclipse-temurin:25-jdk AS build

RUN apt-get update && apt-get install -y --no-install-recommends curl unzip && rm -rf /var/lib/apt/lists/*

WORKDIR /src

COPY kotlin module.yaml ./
COPY src src
COPY resources resources

RUN ./kotlin package -f executable-jar \
    && unzip -q build/tasks/_trainy-rpc_executableJarJvm/trainy-rpc-jvm-executable.jar 'BOOT-INF/lib/*' -d /out

FROM eclipse-temurin:25-jre

COPY --from=build /out/BOOT-INF/lib /app/lib
VOLUME /data

ENTRYPOINT ["java", "-Duser.home=/data", "-cp", "/app/lib/*", "TrainyRichPresenceKt"]
