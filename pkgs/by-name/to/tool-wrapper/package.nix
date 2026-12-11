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
    rev = "19a4d4b193de2d495a40e36f6747e0bb9f6f0005";
    hash = "sha256-3buod3nuA2owSPna5iWb7DOB1YKlz1gjKsIi3/t7Zkg=";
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
