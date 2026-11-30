{
  lib,
  fetchFromGitHub,
  rustPlatform,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "tool-wrapper";
  version = "0.1.0-unstable-2026-11-30";

  src = fetchFromGitHub {
    owner = "ConnorBaker";
    repo = "tool-wrapper";
    rev = "524f41b1058ebada7b7d76f8dd5187f3ad81145b";
    hash = "sha256-XTIlUQ8uTM75+l02mirMZWxnr7fZ8mZ/Et+XReZGIRY=";
  };

  cargoHash = "sha256-0zGrhU1KXMtxwqMhBKwtuZEXw+UM/qMg/E8vcLKDTjo=";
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
