# Homebrew runs the post-install of --HEAD and --build-from-source installs
# from the copy of this file it keeps in the keg, where ../Library does not
# exist. Load Library from the installed tap in that case.
begin
  require_relative "../Library/EmacsBase"
rescue LoadError
  require Tap.fetch("d12frosted", "emacs-plus").path/"Library/EmacsBase"
end

class EmacsPlusAT27 < EmacsBase
  init "27.2", sha256: "b4a7cc4e78e63f378624e0919215b910af5bb2a0afc819fad298272e9f40c1b9", branch: "emacs-27"

  desc "GNU Emacs text editor"
  homepage "https://www.gnu.org/software/emacs/"

  #
  # Options
  #

  # Opt-out
  option "without-cocoa", "Build a non-Cocoa version of Emacs"

  # Opt-in
  option "with-ctags", "Don't remove the ctags executable that Emacs provides"
  option "with-x11", "Experimental: build with x11 support"
  option "with-no-titlebar", "Experimental: build without titlebar"
  option "with-debug", "Build with debug symbols and debugger friendly optimizations"
  option "with-xwidgets", "Experimental: build with xwidgets support"
  option "with-no-frame-refocus", "Disables frame re-focus (ie. closing one frame does not refocus another one)"

  #
  # Dependencies
  #

  depends_on "autoconf" => :build
  depends_on "gnu-sed" => :build
  depends_on "pkg-config" => :build
  depends_on "texinfo" => :build
  depends_on "gnutls"
  depends_on "librsvg"
  depends_on "little-cms2"
  depends_on "jansson"
  depends_on "imagemagick" => :recommended
  depends_on "dbus" => :optional
  depends_on "mailutils" => :optional

  if build.with? "x11"
    depends_on "libxaw"
    depends_on "freetype" => :recommended
    depends_on "fontconfig" => :recommended
  end

  #
  # Incompatible options
  #

  if build.with?("xwidgets") && !((build.with? "cocoa") && (build.without? "x11"))
    odie "--with-xwidgets is not available when building --with-x11"
  end

  #
  #
  # Patches
  #

  if build.with? "no-titlebar"
    local_patch "no-titlebar",
                sha: "fdf8dde63c2e1c4cb0b02354ce7f2102c5f8fd9e623f088860aee8d41d7ad38f"
  end
  if build.with? "xwidgets"
    local_patch "xwidgets_webkit_in_cocoa",
                sha: "683b09c5f91d1ed3a550d10f409647e4ed236d4352464d15baef871546622e40"
  end
  if build.with? "no-frame-refocus"
    local_patch "no-frame-refocus-cocoa",
                sha: "fb5777dc890aa07349f143ae65c2bcf43edad6febfd564b01a2235c5a15fcabd"
  end
  local_patch "fix-window-role", sha: "1f8423ea7e6e66c9ac6dd8e37b119972daa1264de00172a24a79a710efcb8130"
  local_patch "system-appearance", sha: "d774e9da082352999fe3e9d2daa1065ea9bdaa670267caeebf86e01a77dc1d40"
  local_patch "ligatures-freeze-fix", sha: "782a222505ceea31f9032ed55e24dcbd0357b1178b916b536d3eb222c9dc1225"
  local_patch "arm", sha: "344fee330fec4071e29c900093fdf1e2d8a7328df1c75b17e6e9d9a954835741" if build.stable?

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

    # Enable debug symbols in Homebrew's superenv
    ENV.set_debug_symbols if build.with? "debug"

    # Build CFLAGS - pass to configure for includes and defines
    # Note: Homebrew's superenv handles optimization (-O2) and debug (-g) flags
    cflags = []
    cflags << "-DFD_SETSIZE=10000"
    cflags << "-DDARWIN_UNLIMITED_SELECT"
    args << "CFLAGS=#{cflags.join(" ")}"

    args <<
      if build.with? "dbus"
        "--with-dbus"
      else
        "--without-dbus"
      end

    # Note that if ./configure is passed --with-imagemagick but can't find the
    # library it does not fail but imagemagick support will not be available.
    # See: https://debbugs.gnu.org/cgi/bugreport.cgi?bug=24455
    args <<
      if build.with?("imagemagick")
        "--with-imagemagick"
      else
        "--without-imagemagick"
      end

    if build.with? "imagemagick"
      imagemagick_lib_path = Utils::Path.formula_opt_lib("imagemagick")/"pkgconfig"
      ohai "ImageMagick PKG_CONFIG_PATH: ", imagemagick_lib_path
      ENV.prepend_path "PKG_CONFIG_PATH", imagemagick_lib_path
    end

    args << "--with-modules"
    args << "--with-rsvg"
    args << "--without-pop" if build.with? "mailutils"
    args << "--with-xwidgets" if build.with? "xwidgets"

    ENV.prepend_path "PATH", Utils::Path.formula_opt_libexec("gnu-sed")/"gnubin"
    system "./autogen.sh"

    if (build.with? "cocoa") && (build.without? "x11")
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

      # Generate dSYM bundle for debugging BEFORE install (clang stores symbols
      # in .o files, and dsymutil needs them to extract debug info)
      system "dsymutil", "nextstep/Emacs.app/Contents/MacOS/Emacs" if build.with? "debug"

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
    else
      if build.with? "x11"
        # These libs are not specified in xft's .pc. See:
        # https://trac.macports.org/browser/trunk/dports/editors/emacs/Portfile#L74
        # https://github.com/Homebrew/homebrew/issues/8156
        ENV.append "LDFLAGS", "-lfreetype -lfontconfig"
        args << "--with-x"
        args << "--with-gif=no" << "--with-tiff=no" << "--with-jpeg=no"
      else
        args << "--without-x"
      end
      args << "--without-ns"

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

      # Generate dSYM bundle for debugging BEFORE install (non-Cocoa build)
      system "dsymutil", "src/emacs" if build.with? "debug"

      system "make", "install"
    end

    # Follow MacPorts and don't install ctags from Emacs. This allows Vim
    # and Emacs and ctags to play together without violence.
    if build.without? "ctags"
      (bin/"ctags").unlink
      (man1/"ctags.1.gz").unlink
    end

    # Launcher for post_install_steps, see EmacsBase#install_postinstall_launcher
    install_postinstall_launcher
  end

  # Post-install setup: info manuals and re-signing. post_install_steps only
  # takes literal steps, so the Ruby in Library/ runs through
  # scripts/formula-postinstall as a `run` step, via the launcher `install` left
  # in libexec (it knows where the tap checkout is).
  post_install_steps do
    run "emacs-plus-postinstall",
        base:         :libexec,
        args:         ["--prefix", "{{prefix}}", "--install-info"],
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

      If you wish to install Emacs 26 or Emacs 28, use emacs-plus@26 or
      emacs-plus@28 formula respectively.
    EOS
  end

  service do
    run [opt_bin/"emacs", "--fg-daemon"]
    keep_alive crashed: true
    log_path var/"log/emacs-plus@27.stdout.log"
    error_log_path var/"log/emacs-plus@27.stderr.log"
  end

  test do
    assert_equal "4", shell_output("#{bin}/emacs --batch --eval=\"(print (+ 2 2))\"").strip
  end
end
