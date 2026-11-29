#!@shell@
set -e

export PATH="@coreutilsPath@:$PATH"

# 数据目录解析顺序与 nur wrapper 保持一致，两层必须指向同一目录。
QQ_BRIDGE_HOME="${QQ_BRIDGE_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/qq-bridge}"
storeTree=@storeTree@
stamp="$QQ_BRIDGE_HOME/.nix-store-tree"

mkdir -p "$QQ_BRIDGE_HOME"

if [ ! -f "$stamp" ] || [ "$(cat "$stamp")" != "$storeTree" ]; then
  cp -r "$storeTree"/* "$QQ_BRIDGE_HOME/"
  chmod -R u+w "$QQ_BRIDGE_HOME"
  printf '%s\n' "$storeTree" > "$stamp"
fi

exec @nurWrapperBin@ "$@"
