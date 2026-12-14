{
  module = {
    enabled = true;
    packageSet = true;
    mainProgram = "doubao";
    mainPackageInstalled = true;
  };

  app = {
    executable = "doubao";
    stateDirectoryKey = "doubao";
    paths = [ ".local/share/doubao_cli" ];
    persist = [ ".local/share/doubao_cli" ];
    persistedPathKept = true;
    instanceOneStatePath = ".local/state/multi-instance/doubao/1";
    instanceTwoStatePath = ".local/state/multi-instance/doubao/2";
  };

  webmux = {
    globalTitle = "Doubao ACP";
    instanceOneTitle = "Doubao ACP 1";
    instanceTwoTitle = "Doubao ACP 2";
    globalIsDirect = true;
    globalCommandCount = 1;
    instanceOneWrapped = true;
    instanceTwoWrapped = true;
    instanceOneCommandCount = 1;
    instanceTwoCommandCount = 1;
    processExecutables = [ "doubao" ];
    instanceKeys = [
      "doubao-cli"
      "doubao-cli-1"
      "doubao-cli-2"
    ];
  };
}
