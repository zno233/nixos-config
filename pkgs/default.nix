{
  inputs,
  pkgs,
  ...
}:
let
  inherit (inputs) nixpak;

  # wrapper 函数
  wrapper =
    prev: path:
    let
      pkgs = prev;
      inherit (pkgs) lib;
    in
    pkgs.callPackage path {
      mkNixPak = nixpak.lib.nixpak {
        inherit pkgs;
        inherit lib;
      };
      mkAppWrapper =
        package:
        {
          binPath ? "bin/${baseNameOf (lib.getExe package)}",
          prefixPathes ? with pkgs; [ flatpak-xdg-utils ],
          prefixLibraries ? with pkgs; [ libx11 ],
          extraWrapperArgs ? [ ],
        }:
        let
          mainProgram = baseNameOf binPath;
          prefixPathesArg = lib.optionals (builtins.length prefixPathes > 0) [
            "--prefix"
            "PATH"
            ":"
            "${lib.makeBinPath prefixPathes}"
          ];
          prefixLibrariesArg = lib.optionals (builtins.length prefixLibraries > 0) [
            "--prefix"
            "LD_LIBRARY_PATH"
            ":"
            "${lib.makeLibraryPath prefixLibraries}"
          ];
          makeWrapperArgs = prefixPathesArg ++ prefixLibrariesArg ++ extraWrapperArgs;
        in
        (pkgs.runCommandLocal "nixpak-app-wrapper-${mainProgram}"
          {
            inherit (package) passthru;
            nativeBuildInputs = [ pkgs.makeWrapper ];
            meta = { inherit mainProgram; };
          }
          ''makeWrapper '${package}/${binPath}' "$out/bin/${mainProgram}" ${lib.escapeShellArgs makeWrapperArgs}''
        );
    };
in
{
  # 非 nixpak 包（大部分已迁移至 github:zno233/nix-packages，作为 overlay 引入）
  # _2048 = pkgs.callPackage ./apps/2048 { };
  # maple-mono-custom = pkgs.callPackage ./apps/maple-mono { inherit inputs; };
  # zorite = pkgs.callPackage ./apps/zorite { };
  # mark-shot = pkgs.callPackage ./apps/mark-shot { };

  # nixpak 沙箱包装包（来自gh: ryan4yin/nix-config）
  nixpaks = {
    qq = wrapper pkgs ./nixpaks/qq.nix;
    wechat = wrapper pkgs ./nixpaks/wechat.nix;
    # feishu = wrapper pkgs ./nixpaks/feishu.nix;
    # telegram-desktop = wrapper pkgs ./nixpaks/telegram-desktop.nix;
    # spotify = wrapper pkgs ./nixpaks/spotify.nix;
    # wemeet = wrapper pkgs ./nixpaks/wemeet.nix;
    # wpsoffice = wrapper pkgs ./nixpaks/wpsoffice.nix;
  };
}
