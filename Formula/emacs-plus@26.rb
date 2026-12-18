# Homebrew runs the post-install of --HEAD and --build-from-source installs
# from the copy of this file it keeps in the keg, where ../Library does not
# exist. Load Library from the installed tap in that case.
begin
  require_relative "../Library/EmacsBase"
rescue LoadError
  require Tap.fetch("d12frosted", "emacs-plus").path/"Library/EmacsBase"
end

class EmacsPlusAT26 < EmacsBase
  init "26.3", sha256: "4d90e6751ad8967822c6e092db07466b9d383ef1653feb2f95c93e7de66d3485"

  desc "GNU Emacs text editor"
  homepage "https://www.gnu.org/software/emacs/"

  #
  # Dependencies
  #

  depends_on "pkg-config" => :build

  depends_on "gnutls"
  # Emacs 26.x does not support ImageMagick 7:
  # Reported on 2017-03-04: https://debbugs.gnu.org/cgi/bugreport.cgi?bug=25967
  depends_on "imagemagick@6"
  depends_on "librsvg"
  depends_on "little-cms2"

  #
  #
  # Patches
  #

  local_patch "multicolor-fonts", sha: "7597514585c036c01d848b1b2cc073947518522ba6710640b1c027ff47c99ca7"
  local_patch "fix-window-role", sha: "1f8423ea7e6e66c9ac6dd8e37b119972daa1264de00172a24a79a710efcb8130"
  local_patch "fix-unexec", sha: "a1fcfe8020301733a3846cf85b072b461b66e26d15b0154b978afb7a4ec3346b"

  #
  # Install
  #

  def install
    args = %W[
      --disable-dependency-tracking
      --disable-silent-rules
      --enable-locallisppath=#{HOMEBREW_PREFIX}/share/emacs/site-lisp
      --infodir=#{info}/emacs
      --prefix=#{prefix}
    ]

    args << "--with-xml2"
    args << "--with-gnutls"

    # Note that if ./configure is passed --with-imagemagick but can't find the
    # library it does not fail but imagemagick support will not be available.
    # See: https://debbugs.gnu.org/cgi/bugreport.cgi?bug=24455
    args << "--with-imagemagick"

    imagemagick_lib_path = Utils::Path.formula_opt_lib("imagemagick@6")/"pkgconfig"
    ohai "ImageMagick PKG_CONFIG_PATH: ", imagemagick_lib_path
    ENV.prepend_path "PKG_CONFIG_PATH", imagemagick_lib_path
    ENV.append "CFLAGS", "-O2 -DFD_SETSIZE=10000 -DDARWIN_UNLIMITED_SELECT"

    args << "--with-modules"
    args << "--with-rsvg"

    args << "--with-ns" << "--disable-ns-self-contained"

    system "./configure", *args

    # Disable aligned_alloc on Mojave. See issue: https://github.com/daviderestivo/homebrew-emacs-head/issues/15
    if OS.mac? && MacOS.version <= :mojave
      ohai "Force disabling of aligned_alloc on macOS <= Mojave"
      configure_h_filtered = File.read("src/config.h")
                                 .gsub("#define HAVE_ALIGNED_ALLOC 1", "#undef HAVE_ALIGNED_ALLOC")
                                 .gsub("#define HAVE_DECL_ALIGNED_ALLOC 1", "#undef HAVE_DECL_ALIGNED_ALLOC")
                                 .gsub("#define HAVE_ALLOCA 1", "#undef HAVE_ALLOCA")
                                 .gsub("#define HAVE_ALLOCA_H 1", "#undef HAVE_ALLOCA_H")
      File.write("src/config.h", configure_h_filtered)
    end

    system "make"
    system "make", "install"

    icons_dir = buildpath/"nextstep/Emacs.app/Contents/Resources"

    # Apply custom icon from build.yml
    apply_custom_icon(icons_dir)

    prefix.install "nextstep/Emacs.app"

    # Replace the symlink with one that avoids starting Cocoa.
    (bin/"emacs").unlink # Kill the existing symlink
    (bin/"emacs").write <<~EOS
      #!/bin/bash
      exec #{prefix}/Emacs.app/Contents/MacOS/Emacs "$@"
    EOS

    # Follow MacPorts and don't install ctags from Emacs. This allows Vim
    # and Emacs and ctags to play together without violence.
    (bin/"ctags").unlink
    (man1/"ctags.1.gz").unlink

    # Launcher for post_install_steps, see EmacsBase#install_postinstall_launcher
    install_postinstall_launcher
  end

  # Post-install setup: re-signing Emacs.app. post_install_steps only takes
  # literal steps, so the Ruby in Library/ runs through
  # scripts/formula-postinstall as a `run` step, via the launcher `install` left
  # in libexec (it knows where the tap checkout is).
  post_install_steps do
    run "emacs-plus-postinstall",
        base:         :libexec,
        args:         ["--prefix", "{{prefix}}"],
        print_stdout: true
  end

  def caveats
    <<~EOS
      Emacs.app was installed to:
        #{opt_prefix}

      Formulas don't install apps into /Applications. If that is what you
      want, the emacs-plus-app casks are the better fit, though they ship
      Emacs 31 and newer:
        brew install --cask emacs-plus-app

      With this formula you can still put it there yourself:
      - copy it, and after each upgrade remove the copy and copy it again:
          cp -R "#{opt_prefix}/Emacs.app" /Applications/
      - or symlink it; the link follows upgrades, but Spotlight may not
        show it:
          ln -s "#{opt_prefix}/Emacs.app" /Applications/

      The `emacs` command always runs this formula's own Emacs.app.
    EOS
  end

  service do
    run [opt_bin/"emacs", "--fg-daemon"]
    keep_alive crashed: true
    log_path var/"log/emacs-plus@26.stdout.log"
    error_log_path var/"log/emacs-plus@26.stderr.log"
  end

  test do
    assert_equal "4", shell_output("#{bin}/emacs --batch --eval=\"(print (+ 2 2))\"").strip
  end
end
