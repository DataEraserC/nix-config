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
      paths = [
        ".gemini"
        ".config/antigravity"
      ];
      seedFiles = {
        ".gemini/antigravity-cli/cache/antigravity-keyring-unavailable" = "4102444800\n";
        ".gemini/cache/antigravity-keyring-unavailable" = "4102444800\n";
      };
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
      seedFiles = {
        ".gemini/cache/antigravity-keyring-unavailable" = "4102444800\n";
      };
      userDataDir = ".config/Antigravity IDE";
      desktop = {
        label = "Antigravity IDE";
        icon = "antigravity-ide";
        wmclass = "Antigravity IDE";
      };
      instances = 2;
    };
    agySpec = "agy|agy|antigravity-cli|.gemini|.config/antigravity|~/run/user/{uid}/bus";
    ideSpec = "antigravity-ide|antigravity-ide|antigravity-ide|.config/Antigravity IDE|.antigravity-ide|.config/antigravity|.gemini|@.config/Antigravity IDE";
    idePreserved = [
      ".config/antigravity"
      ".config/Antigravity IDE"
      ".antigravity-ide"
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
