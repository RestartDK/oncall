{
  description = "Oncall web client and API server";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/ff8c1669a92f2e940794464130164ea73ed8c9a6";

  outputs =
    { nixpkgs, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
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

      # Only the frozen dependency install needs network access. Keep the
      # workspace layout so Bun's relative package links still resolve.
      lockId = builtins.substring 0 12 (builtins.hashFile "sha256" ./bun.lock);
      dependencies =
        pkgs.runCommand "oncall-dependencies-${lockId}"
          {
            nativeBuildInputs = [ pkgs.bun ];
            SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
            outputHashMode = "recursive";
            outputHashAlgo = "sha256";
            outputHash = "sha256-Vr9JkEFPLRNg/cCdXZSFi2D2LC/a4wRxUkKepOURnOc=";
          }
          ''
            export HOME="$TMPDIR"
            cp -R ${source manifests} workspace
            chmod -R u+w workspace
            cd workspace
            bun install --frozen-lockfile --ignore-scripts
            mkdir -p "$out"
            for modules in node_modules packages/*/node_modules; do
              if [ -d "$modules" ]; then
                mkdir -p "$out/$(dirname "$modules")"
                mv "$modules" "$out/$modules"
              fi
            done
          '';

      serverSources = [
        ./packages/server/tsconfig.json
        (fileset.fileFilter (file: file.hasExt "ts") ./packages/server/src)
      ];
      workspace = paths: ''
        export HOME="$TMPDIR" NODE_ENV=production
        cp -R ${source (manifests ++ serverSources ++ paths)} workspace
        chmod -R u+w workspace
        cp -R ${dependencies}/. workspace/
        cd workspace
      '';
    in
    {
      formatter.x86_64-linux = pkgs.nixfmt-tree;

      packages.x86_64-linux = {
        client =
          pkgs.runCommand "oncall-client"
            {
              nativeBuildInputs = [
                pkgs.bun
                pkgs.nodejs
              ];
            }
            (
              workspace [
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
              ]
              + ''
                chmod -R u+w node_modules packages
                patchShebangs --build node_modules packages/*/node_modules
                bun run build
                test -s packages/client/dist/index.html
                mv packages/client/dist "$out"
              ''
            );

        server =
          pkgs.runCommand "oncall-server"
            {
              nativeBuildInputs = [
                pkgs.bun
                pkgs.makeWrapper
              ];
              meta.mainProgram = "server";
            }
            (
              workspace [ ]
              + ''
                cat > entry.ts <<'EOF'
                import app from './packages/server/src/index.ts';
                Bun.serve({ hostname: 'localhost', port: Number(process.env.PORT ?? 3000), fetch: app.fetch });
                EOF
                mkdir -p "$out/lib"
                bun build entry.ts --target=bun --env=disable --outfile="$out/lib/server.js"
                makeWrapper ${pkgs.bun}/bin/bun "$out/bin/server" \
                  --chdir "$out" --set NODE_ENV production \
                  --add-flags "--no-env-file --no-install $out/lib/server.js"
              ''
            );
      };
    };
}
