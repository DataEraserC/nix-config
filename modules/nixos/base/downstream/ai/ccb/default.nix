{
  config,
  lib,
  pkgs,
  myvars,
  content-extractor,
  nur-DataEraserC,
  ...
}:
# CCB（ChatChatBridge）本地仓库服务。
#
# 当前阶段不由 Nix 构建或打包 ChatChatBridge 源码：服务直接运行
# <repoDir>/target/release/ 下本地构建的二进制，配置与状态放在用户目录，
# 便于开发迭代；nix-config 只负责生成开机自启的 systemd --user 单元。
let
  cfg = config.modules.ccb;
  home = config.users.users.${myvars.username}.home;
  userProfileBin = "/etc/profiles/per-user/${myvars.username}/bin";
  basePath = "/run/current-system/sw/bin:${userProfileBin}:/run/wrappers/bin";
  contentExtractorPlugin = content-extractor.packages.${pkgs.system}.ccb-plugin;
  cuaCli = nur-DataEraserC.packages.${pkgs.system}.cua-cli;
in
{
  options.modules.ccb = {
    enable = lib.mkEnableOption "CCB（ChatChatBridge）本地仓库网关服务";

    repoDir = lib.mkOption {
      type = lib.types.str;
      default = "${home}/Documents/code/ChatChatBridge";
      description = "ChatChatBridge 本地仓库目录；服务运行其 target/release 下的二进制，不由 Nix 构建。";
    };

    configDir = lib.mkOption {
      type = lib.types.str;
      default = "${home}/.config/ccb";
      description = "CCB 配置目录（gateway.toml、bootstrap.toml、config.key）。";
    };

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "${home}/.local/state/ccb";
      description = "CCB 状态目录（SQLite 数据库、ACP 会话库与 Agent 工作目录）。";
    };
  };

  config = lib.mkIf cfg.enable {
    # External CCB plugins installed through Nix:
    # - content-extractor plugin + cua CLI (the cua-sandbox plugin itself runs
    #   from the local ChatChatBridge release build, like the gateway).
    environment.systemPackages = [
      contentExtractorPlugin
      cuaCli
    ];

    systemd.user.services.ccb-gateway = {
      description = "CCB gateway (ChatChatBridge, local release build)";
      wantedBy = [ "default.target" ];
      unitConfig = {
        After = [ "network.target" ];
        StartLimitIntervalSec = 60;
        StartLimitBurst = 3;
      };
      serviceConfig = {
        Type = "simple";
        WorkingDirectory = cfg.repoDir;
        Environment = [
          "PATH=${basePath}"
          "HOME=${home}"
          "XDG_STATE_HOME=${home}/.local/state"
          "CCB_CONFIG_KEY_FILE=${cfg.configDir}/config.key"
        ];
        ExecStartPre = [
          "${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg "${cfg.stateDir}/workspace"}"
        ];
        ExecStart = "${cfg.repoDir}/target/release/ccb-gateway --config ${cfg.configDir}/gateway.toml --bootstrap ${cfg.configDir}/bootstrap.toml";
        Restart = "on-failure";
        RestartSec = 3;
        UMask = "0077";
        StateDirectory = "ccb";
        StateDirectoryMode = "0700";
      };
    };
  };
}
