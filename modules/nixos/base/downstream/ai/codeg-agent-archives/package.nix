{ pkgs }:
pkgs.buildGoModule {
  pname = "codeg-agent-archives";
  version = "0.1.0";
  src = ./src;
  vendorHash = null;
  subPackages = [
    "cmd/archive"
    "cmd/register"
  ];
  doCheck = true;
  meta = {
    description = "Loopback archive server and registrar for Codeg ACP agents";
    mainProgram = "archive";
  };
}
