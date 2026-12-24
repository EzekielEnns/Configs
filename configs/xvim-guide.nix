{ config, ... }:
# How to use xvim, for the agents on the desktop: Claude and Pi. On the Mac configs/xvim.nix does
# this, along with putting xvim in Neovim's place. The program itself is in the user's Nix profile
# (package.nix in ~/Documents/repos/xvim), and the guide is read straight from that repo, so a pull
# there updates it without a rebuild.
let
  guide = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/Documents/repos/xvim/SKILL.md";
in
{
  home.file.".claude/skills/xvim/SKILL.md".source = guide;
  home.file.".pi/agent/skills/xvim/SKILL.md".source = guide;
}
