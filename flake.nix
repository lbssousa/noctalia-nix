{
  description = "Noctalia, Noctalia Greeter, Umbriel, Luciole e secret-prompts com os patches de lbssousa, num só nixpkgs e no Cachix lbssousa-noctalia";

  # Os hosts que consomem este flake devem seguir o nixpkgs dele
  # (`nixpkgs.follows = "noctalia-nix/nixpkgs"`): assim as derivações são as
  # mesmas que o CI compilou e publicou no Cachix.
  nixConfig = {
    extra-substituters = [ "https://lbssousa-noctalia.cachix.org" ];
    extra-trusted-public-keys = [
      "lbssousa-noctalia.cachix.org-1:pzuER80zi7qmrqjkVy/2sifDJogy+QR9F9z/p4CBjF4="
    ];
  };

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    # Forks com os patches como commits no branch nix-config, rebaseado sobre
    # as releases (Noctalia, greeter) ou o main (Umbriel) do upstream pelo
    # workflow daily.yml.
    noctalia = {
      url = "github:lbssousa/noctalia/nix-config";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    noctalia-greeter = {
      url = "github:lbssousa/noctalia-greeter/nix-config";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    umbriel = {
      url = "github:lbssousa/umbriel/nix-config";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.xdg-desktop-portal-umbriel.inputs.nixpkgs.follows = "nixpkgs";
    };

    # Sem patches, no mesmo nixpkgs e no mesmo cache.
    luciole = {
      url = "github:noctalia-dev/luciole";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    noctalia-secret-prompts = {
      url = "github:lbssousa/noctalia-secret-prompts";
      flake = false;
    };

    # Pollen Desktop, o sucessor da Noctalia: um monorepo que já traz o
    # Umbriel, o portal e o Luciole. O fork recebe no branch nix-config os
    # patches portados da família Noctalia, rebaseados sobre o main do upstream
    # (ainda sem releases). Fica ao lado dela até a troca (overlays.pollen,
    # packages.pollen-all).
    pollen = {
      url = "github:lbssousa/pollen/nix-config";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      noctalia,
      noctalia-greeter,
      umbriel,
      luciole,
      noctalia-secret-prompts,
      pollen,
      ...
    }:
    let
      systems = [ "x86_64-linux" ];
      forEachSystem = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      packagesFor =
        pkgs:
        let
          inherit (pkgs.stdenv.hostPlatform) system;
        in
        {
          noctalia = noctalia.packages.${system}.default;
          noctalia-greeter = noctalia-greeter.packages.${system}.default;
          umbriel = umbriel.packages.${system}.default;
          xdg-desktop-portal-umbriel = umbriel.packages.${system}.xdg-desktop-portal-umbriel;
          luciole = luciole.packages.${system}.default;
          noctalia-secret-prompts = pkgs.callPackage "${noctalia-secret-prompts}/nix/package.nix" { };
        };

      # Com os nomes do upstream: umbriel, xdg-desktop-portal-umbriel e luciole
      # são os do monorepo e, no overlay, substituem os de packagesFor.
      pollenFor =
        pkgs:
        let
          upstream = pollen.packages.${pkgs.stdenv.hostPlatform.system};
        in
        upstream
        // {
          # A tela de bloqueio usa a pilha PAM que o nix-config-noctalia já
          # mantém para isso (security/pam-policy.nix), e não a "login".
          pollen-greeter = upstream.pollen-greeter.overrideAttrs (old: {
            mesonFlags = old.mesonFlags ++ [ "-Dpam_service=noctalia-lock" ];
          });
          pinentry-pollen = upstream.pinentry-pollen.override {
            terminalPinentry = pkgs.pinentry-curses;
          };
        };
    in
    {
      # Os pacotes vêm deste flake (do nixpkgs dele), não do conjunto de quem
      # aplica o overlay: com o nixpkgs seguido, são as mesmas derivações do
      # cache.
      overlays.default =
        final: _prev: packagesFor nixpkgs.legacyPackages.${final.stdenv.hostPlatform.system};

      # Aplicado depois do default, troca a família Noctalia pela do Pollen.
      # Os nomes dos pacotes vêm do input, por isso o sistema sai do prev (pelo
      # final seria recursão infinita) e os que o Pollen não atende ficam de
      # fora (o pkgsi686Linux dos hosts também recebe os overlays).
      overlays.pollen =
        _final: prev:
        let
          inherit (prev.stdenv.hostPlatform) system;
        in
        nixpkgs.lib.optionalAttrs (pollen.packages ? ${system}) (
          pollenFor nixpkgs.legacyPackages.${system}
        );

      packages = forEachSystem (
        pkgs:
        let
          pkgs' = packagesFor pkgs;
          pollen' = pollenFor pkgs;
        in
        pkgs'
        # pollen-umbriel, pollen-luciole...: o prefixo evita a colisão de nomes.
        // nixpkgs.lib.mapAttrs' (
          name:
          nixpkgs.lib.nameValuePair (if nixpkgs.lib.hasInfix "pollen" name then name else "pollen-${name}")
        ) pollen'
        // {
          all = pkgs.linkFarm "noctalia-nix-all" (
            nixpkgs.lib.mapAttrsToList (name: path: { inherit name path; }) pkgs'
          );
          # À parte do "all": uma quebra no Pollen não segura a Noctalia.
          pollen-all = pkgs.linkFarm "noctalia-nix-pollen-all" (
            nixpkgs.lib.mapAttrsToList (name: path: { inherit name path; }) pollen'
          );
          default = self.packages.${pkgs.stdenv.hostPlatform.system}.all;
        }
      );

      checks = forEachSystem (pkgs: packagesFor pkgs);

      formatter = forEachSystem (pkgs: pkgs.nixfmt-tree);
    };
}
