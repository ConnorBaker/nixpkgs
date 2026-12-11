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
    rev = "f5dfb03c01728e2d866648f05ea2327981b69dd1";
    hash = "sha256-40kRP6sXvA+q11ZnojvGjaY6qgf4zO0fUHmwrShYKPI=";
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
