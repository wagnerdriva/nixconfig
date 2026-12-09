{
  autoPatchelfHook,
  fetchurl,
  lib,
  libGL,
  libgcc,
  libxcb,
  libxkbcommon,
  makeWrapper,
  stdenv,
  wayland,
}:
# Herdr desktop app. Its terminals run in herdr-core (packages/herdr-core.nix),
# which must be on PATH here and on every machine added in the app.
# Self-updates can't replace a /nix/store binary, so HERDR_APP_NO_UPDATE turns
# them off; new versions come from bumping version and hash here.
stdenv.mkDerivation (finalAttrs: {
  pname = "herdr-app";
  version = "0.1.21";

  src = fetchurl {
    url = "https://releases.herdr.dev/app/${finalAttrs.version}/herdr-app-linux-x86_64.tar.gz";
    hash = "sha256-vNUFWyMJJozdnn+ktt36Pjq8XG/7Ez3L5hzqRKSlHTU=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
  ];

  buildInputs = [
    libgcc
    libxcb
    libxkbcommon
  ];

  # Loaded with dlopen at runtime, so autoPatchelf adds them to the RUNPATH.
  runtimeDependencies = [
    libGL
    libxkbcommon
    wayland
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 herdr-app $out/libexec/herdr-app/herdr-app
    makeWrapper $out/libexec/herdr-app/herdr-app $out/bin/herdr-app \
      --set HERDR_APP_NO_UPDATE 1
    install -Dm444 herdr-app.svg $out/share/icons/hicolor/scalable/apps/herdr-app.svg
    install -Dm444 /dev/stdin $out/share/applications/herdr-app.desktop <<EOF
    [Desktop Entry]
    Type=Application
    Name=Herdr
    Comment=Terminals and coding agents that keep running
    Exec=$out/bin/herdr-app
    Icon=herdr-app
    Terminal=false
    Categories=Development;
    StartupWMClass=herdr-app
    EOF
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    [ "$($out/bin/herdr-app --version)" = "herdr-app ${finalAttrs.version}" ]
  '';

  meta = {
    description = "Desktop app for running coding agents on herdr-core";
    homepage = "https://herdr.dev";
    license = lib.licenses.asl20;
    mainProgram = "herdr-app";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
