{
  module = {
    agyEnabled = true;
    agyInstalled = true;
    agyNotInHome = true;
    agyMainProgram = "agy";
    ideEnabled = true;
    ideInstalled = true;
    ideMainProgram = "antigravity-ide";
    nixLdOff = true;
  };

  multiInstance = {
    enabled = true;
    agy = {
      executable = "agy";
      stateDirectoryKey = "antigravity-cli";
      paths = [ ".gemini" ];
      desktop = null;
      instances = null;
    };
    ide = {
      executable = "antigravity-ide";
      stateDirectoryKey = null;
      paths = [
        ".config/Antigravity IDE"
        ".antigravity-ide"
        ".config/antigravity"
        ".gemini"
      ];
      userDataDir = ".config/Antigravity IDE";
      desktop = {
        label = "Antigravity IDE";
        icon = "antigravity-ide";
        wmclass = "Antigravity IDE";
      };
      instances = 2;
    };
    agySpec = "agy|agy|antigravity-cli|.gemini";
    ideSpec = "antigravity-ide|antigravity-ide|antigravity-ide|.config/Antigravity IDE|.antigravity-ide|.config/antigravity|.gemini|@.config/Antigravity IDE";
    idePreserved = [
      ".config/Antigravity IDE"
      ".antigravity-ide"
      ".config/antigravity"
    ];
    geminiInMultiInstance = false;
  };

  webmux = {
    agyKeys = [
      "agy-cli"
      "agy-cli-2"
    ];
    agyInstanceOne = true;
    agyInstanceTwo = true;
  };
}
