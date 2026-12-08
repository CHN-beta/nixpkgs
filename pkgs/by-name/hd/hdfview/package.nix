{
  lib,
  stdenv,
  fetchFromGitHub,
  maven,
  jdk21,
  swt,
  hdf4,
  hdf5_2,
  gtk3,
  glib,
  libxtst,
  wrapGAppsHook3,
  makeWrapper,
  makeDesktopItem,
  copyDesktopItems,
  stripJavaArchivesHook,
}:

let
  hdf4Java = (hdf4.override { javaSupport = true; }).out;
  hdf5Java = (hdf5_2.override { javaSupport = true; }).out;
  swtJdk = swt.override { jdk = jdk21; };
in
maven.buildMavenPackage (finalAttrs: {
  pname = "hdfview";
  version = "3.5.0";

  src = fetchFromGitHub {
    owner = "HDFGroup";
    repo = "hdfview";
    tag = "v${finalAttrs.version}";
    hash = "sha256-9UYz2kPpGL2P0ZOWWQb4Cqkj3wl8w4K4vmnEC2QamrM=";
  };

  mvnJdk = jdk21;
  mvnHash = "sha256-f0fCrMh6TfMXqz+Dh4klnIC87hII1f/TI/BVoRWa2dY=";
  doCheck = false;

  # Skip JaCoCo agent/reporting and only copy runtime dependencies into target/lib
  mvnParameters = "-Djacoco.skip=true -DincludeScope=runtime";

  postPatch = ''
    hdf4Jar=$(basename ${hdf4Java}/lib/jarhdf-*.jar)
    hdf4Ver=''${hdf4Jar#jarhdf-}
    hdf4Ver=''${hdf4Ver%.jar}

    hdf5Jar=$(basename ${hdf5Java}/lib/jarhdf5-*.jar)
    hdf5Ver=''${hdf5Jar#jarhdf5-}
    hdf5Ver=''${hdf5Ver%.jar}

    substituteInPlace pom.xml \
      --replace-fail "<hdf.version>4.4.0</hdf.version>" "<hdf.version>$hdf4Ver</hdf.version>" \
      --replace-fail "<hdf5.version>2.2.0</hdf5.version>" "<hdf5.version>$hdf5Ver</hdf5.version>"

    cat > build.properties << EOF
    hdf5.lib.dir=${hdf5Java}/lib
    hdf5.plugin.dir=${hdf5Java}/lib/plugin
    hdf.lib.dir=${hdf4Java}/lib
    platform.hdf.lib=${hdf5Java}/lib:${hdf4Java}/lib
    EOF
  '';

  mvnFetchExtraArgs = {
    preBuild = ''
      mvn -B verify -pl repository -Dmaven.repo.local=$out/.m2 -DskipTests -Djacoco.skip=true
    '';
    postInstall = ''
      rm -rf $out/.m2/{fits,netcdf,jarhdf,jarhdf5,org/eclipse/local,org/hdfgroup}
      find $out/.m2 -name 'maven-metadata-local.xml' -delete
    '';
  };

  afterDepsSetup = ''
    mvn -o -nsu verify -pl repository "-Dmaven.repo.local=$mvnDeps/.m2" -DskipTests -Djacoco.skip=true
  '';

  nativeBuildInputs = [
    copyDesktopItems
    makeWrapper
    stripJavaArchivesHook
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [
    wrapGAppsHook3
  ];

  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    gtk3
  ];

  dontWrapGApps = true;

  desktopItems = [
    (makeDesktopItem {
      name = "HDFView";
      desktopName = "HDFView";
      exec = "HDFView %f";
      icon = "HDFView";
      comment = finalAttrs.finalPackage.meta.description;
      categories = [
        "Science"
        "DataVisualization"
      ];
    })
  ];

  installPhase = ''
    runHook preInstall

    mkdir -p $out/bin $out/share/hdfview/lib
    cp -a libs/*.jar $out/share/hdfview/lib/
    cp -a hdfview/target/lib/*.jar $out/share/hdfview/lib/

    # Replace Maven Central's prebuilt SWT jar with nixpkgs' SWT
    rm -f $out/share/hdfview/lib/org.eclipse.swt*.jar
    ln -s ${swtJdk}/jars/swt.jar $out/share/hdfview/lib/swt.jar

    if [ -d docs/UsersGuide ]; then
      mkdir -p $out/share/hdfview/doc
      cp -a docs/UsersGuide/. $out/share/hdfview/doc/
    fi
    for size in 16 32 64 128 256 512 1024; do
      install -Dm644 "hdfview/src/main/java/hdf/view/icons/hdfview''${size}.png" \
        "$out/share/icons/hicolor/''${size}x''${size}/apps/HDFView.png"
    done

    runHook postInstall
  '';

  postFixup = ''
    makeWrapper ${jdk21}/bin/java $out/bin/HDFView \
      "''${gappsWrapperArgs[@]}" \
      ${lib.optionalString stdenv.hostPlatform.isLinux ''
        --prefix LD_LIBRARY_PATH : "${
          lib.makeLibraryPath [
            swtJdk
            gtk3
            glib
            libxtst
            hdf5Java
            hdf4Java
          ]
        }" \
      ''} \
      ${lib.optionalString stdenv.hostPlatform.isDarwin ''
        --add-flags "-XstartOnFirstThread" \
      ''} \
      --add-flags "-Xmx1024M" \
      --add-flags "-Djava.library.path=${
        lib.makeLibraryPath [
          swtJdk
          hdf5Java
          hdf4Java
        ]
      }" \
      --add-flags "-Dhdfview.root=$out/share/hdfview" \
      --add-flags "--add-opens=java.base/java.lang=ALL-UNNAMED" \
      --add-flags "--add-opens=java.base/java.time=ALL-UNNAMED" \
      --add-flags "--add-opens=java.base/java.time.format=ALL-UNNAMED" \
      --add-flags "--add-opens=java.base/java.util=ALL-UNNAMED" \
      --add-flags "--enable-native-access=ALL-UNNAMED" \
      --add-flags "-cp" \
      --add-flags "$out/share/hdfview/lib/*" \
      --add-flags "hdf.view.HDFView"
  '';

  meta = {
    description = "Visual tool for browsing and editing HDF4 and HDF5 files";
    license = lib.licenses.free; # BSD-like
    homepage = "https://www.hdfgroup.org/downloads/hdfview";
    downloadPage = "https://github.com/HDFGroup/hdfview";
    platforms = lib.platforms.unix;
    maintainers = with lib.maintainers; [ jiegec ];
    mainProgram = "HDFView";
  };
})
