{
  flake.modules.nixos.xserver = {
    services = {
      xserver = {
        enable = true;
        xkb.layout = "us";
        exportConfiguration = true;
      };

      libinput = {
        enable = true;
      };
    };
  };
}
