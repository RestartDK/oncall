{
  description = "Oncall web client and API server";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/ff8c1669a92f2e940794464130164ea73ed8c9a6";
  inputs.bun2nix.url = "github:nix-community/bun2nix/0f2a1f0b6f42cebe3b149bf62d38754c5e0e9729";
  inputs.bun2nix.inputs.nixpkgs.follows = "nixpkgs";

  outputs =
    { nixpkgs, bun2nix, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      b2n = bun2nix.packages.x86_64-linux.default;
      inherit (pkgs.lib) fileset;
      source =
        paths:
        fileset.toSource {
          root = ./.;
          fileset = fileset.unions paths;
        };
      manifests = [
        ./bun.lock
        ./package.json
        ./packages/api/package.json
        ./packages/client/package.json
        ./packages/server/package.json
      ];

      dependencies = b2n.fetchBunDeps {
        # Bun links the local workspaces from src, not from the registry cache.
        bunNix =
          { fetchurl, ... }:
          pkgs.lib.filterAttrs (_: dep: dep != null) (
            pkgs.callPackage ./bun.nix {
              inherit fetchurl;
              copyPathToStore = _: null;
            }
          );
      };
      serverSources = [
        ./packages/server/tsconfig.json
        (fileset.fileFilter (file: file.hasExt "ts") ./packages/server/src)
      ];
      workspace = paths: {
        src = source (manifests ++ serverSources ++ paths);
        nativeBuildInputs = [
          b2n.hook
          pkgs.makeWrapper
        ];
        bunDeps = dependencies;
        bunInstallFlags = [
          "--offline"
          "--frozen-lockfile"
          "--backend=copyfile"
        ];
        dontRunLifecycleScripts = true;
      };
    in
    {
      formatter.x86_64-linux = pkgs.nixfmt-tree;
      checks.x86_64-linux.dependencies = dependencies;

      packages.x86_64-linux = {
        bun2nix = b2n;
        client = pkgs.stdenvNoCC.mkDerivation (
          (workspace [
            ./packages/api/src/index.ts
            ./packages/client/index.html
            ./packages/client/public/logo.svg
            ./packages/client/tsconfig.json
            ./packages/client/tsconfig.app.json
            ./packages/client/tsconfig.node.json
            ./packages/client/vite.config.ts
            (fileset.fileFilter (
              file:
              builtins.any file.hasExt [
                "ts"
                "tsx"
                "css"
                "svg"
              ]
            ) ./packages/client/src)
          ])
          // {
            name = "oncall-client";
            buildPhase = ''
              NODE_ENV=production bun --bun run build
            '';
            installPhase = ''
              test -s packages/client/dist/index.html
              mv packages/client/dist "$out"
            '';
          }
        );

        server = pkgs.stdenvNoCC.mkDerivation (
          (workspace [ ])
          // {
            name = "oncall-server";
            meta.mainProgram = "server";
            buildPhase = ''
              cat > entry.ts <<'EOF'
              import app from './packages/server/src/index.ts';
              Bun.serve({ hostname: '127.0.0.1', port: Number(process.env.PORT ?? 3000), fetch: app.fetch });
              EOF
              NODE_ENV=production bun build entry.ts --target=bun --env=disable --outfile=server.js
            '';
            installPhase = ''
              install -Dm644 server.js "$out/lib/server.js"
              makeWrapper ${pkgs.bun}/bin/bun "$out/bin/server" \
                --chdir "$out" --set NODE_ENV production \
                --add-flags "--no-env-file --no-install $out/lib/server.js"
            '';
          }
        );
      };
    };
}
