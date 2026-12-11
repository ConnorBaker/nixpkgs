{
  lib,
  fetchFromGitHub,
  rustPlatform,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "tool-wrapper";
  version = "0.1.0-unstable-2026-12-11";

  src = fetchFromGitHub {
    owner = "ConnorBaker";
    repo = "tool-wrapper";
    rev = "7bd6b1404095ee7aacd653aa18c9837b6e2a4f66";
    hash = "sha256-/Zlxmnn7fj6sFnqt/CkWpNTf4gjuwXmImuf9Q3foNDg=";
  };

  cargoHash = "sha256-upfjL26nP/A5W/By6oQ3UmZlkmxKJDEGSI2111Udpx8=";
  buildFeatures = [ "wrapper" ];
  cargoTestFlags = [
    "--all-features"
    "--all-targets"
  ];

  passthru.installAdjacentWrapper = "${finalAttrs.src}/nix/install-adjacent-wrapper.sh";

  meta = {
    description = "Linux executable wrappers and reproducible artifact editing";
    homepage = "https://github.com/ConnorBaker/tool-wrapper";
    license = lib.licenses.mit;
    maintainers = [ lib.maintainers.connorbaker ];
    mainProgram = "tool-wrapper";
    platforms = lib.platforms.linux;
  };
})
