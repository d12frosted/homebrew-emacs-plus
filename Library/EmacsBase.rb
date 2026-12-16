require_relative "UrlResolver"
require_relative "BuildConfig"
require_relative "PlistExtras"

class CopyDownloadStrategy < AbstractFileDownloadStrategy
  def initialize(url, name, version, **meta)
    super
    @cached_location = Pathname.new url
  end
end

class EmacsBase < Formula
  EMACS_GIT_URL = "https://github.com/emacs-mirror/emacs.git"

  # Resolve a pinned revision from build.yml config or environment variable.
  # Returns revision string or nil.
  def self.resolve_revision(major_version)
    revision_from_config(major_version) || ENV["HOMEBREW_EMACS_PLUS_#{major_version}_REVISION"]
  end

  def self.init(version_str, sha256: nil, branch: nil)
    major_version = version_str.split(".").first.to_i
    @@urlResolver = UrlResolver.new(major_version, ENV["HOMEBREW_EMACS_PLUS_MODE"] || "remote")
    # Derive formula_root from this file's location (Library/..) rather
    # than Dir.pwd: since Homebrew 5.1.15 formulas are loaded inside the
    # build sandbox whose working directory is a temporary directory
    # unrelated to the checkout.
    @@formula_root = begin
      tap = Tap.fetch(TAP_OWNER, TAP_REPO)
      ENV["HOMEBREW_EMACS_PLUS_MODE"] == "local" || !tap.installed? ?
        UrlResolver::REPO_ROOT : tap.path.to_s
    end

    # Always set explicit version to prevent nil when URL is overridden
    version version_str

    if sha256
      # Stable release: set tarball URL, mirror, and checksum
      url "https://ftpmirror.gnu.org/emacs/emacs-#{version_str}.tar.xz"
      mirror "https://ftp.gnu.org/gnu/emacs/emacs-#{version_str}.tar.xz"
      self.sha256 sha256

      # Override stable URL with git if a revision is pinned
      if (rev = resolve_revision(major_version))
        url EMACS_GIT_URL, :revision => rev
      end
    end

    if branch
      if sha256
        # Stable formula with head support
        head do
          if (rev = EmacsBase.resolve_revision(major_version))
            url EmacsBase::EMACS_GIT_URL, :revision => rev
          else
            url EmacsBase::EMACS_GIT_URL, :branch => branch
          end
        end
      else
        # Dev formula: main URL is always git
        if (rev = resolve_revision(major_version))
          url EMACS_GIT_URL, :revision => rev
        else
          url EMACS_GIT_URL, :branch => branch
        end
      end
    end
  end

  def self.local_patch(name, sha:)
    patch do
      url (@@urlResolver.patch_url name), :using => CopyDownloadStrategy
      sha256 sha
    end
  end

  # Like local_patch, but only for the stable release tarball, not --HEAD.
  # Use it for upstream fixes that the release lacks but the branch HEAD
  # builds already has, where the patch would fail to apply on HEAD.
  def self.stable_local_patch(name, sha:)
    stable.patch do
      url (@@urlResolver.patch_url name), :using => CopyDownloadStrategy
      sha256 sha
    end
  end

  # Read revision from build.yml at class definition time
  # Returns revision string for given version, or nil if not set
  # Note: This runs at class load time, so we silently ignore config errors here.
  # The error will be shown with full details when the formula actually runs.
  def self.revision_from_config(version)
    begin
      result = BuildConfig.load_config
      config = result[:config]

      # Supports: revision: "abc" (single, applies to all versions) or
      # revision: { "default": "abc", "30": "def" } (version map)
      BuildConfig.resolve_versioned(config["revision"], version)
    rescue BuildConfig::ConfigurationError
      # Silently ignore - error will be shown with full context during formula run
      nil
    rescue
      # Silently ignore other errors at class load time
      nil
    end
  end

  # ============================================================
  # Community Patches & Icons System
  # ============================================================

  def custom_config
    @custom_config ||= load_custom_config
  end

  def custom_config_source
    @custom_config_source
  end

  def load_custom_config
    result = BuildConfig.load_config
    @custom_config_source = result[:source]

    if result[:source]
      ohai "Loaded build config from: #{result[:source]}"
      BuildConfig.print_config(result[:config], result[:source], context: :formula, output: method(:puts))
    end

    result[:config]
  end

  def registry
    @registry ||= BuildConfig.registry
  end

  # Format maintainer for display - delegate to BuildConfig
  def format_maintainer(maintainer)
    BuildConfig.format_maintainer(maintainer)
  end

  def self.formula_root
    @@formula_root
  end

  def formula_root
    @@formula_root
  end

  # Major Emacs version ("30", "31", ...) used to resolve version-mapped
  # build.yml values (icon, patches, revision)
  def major_version
    version.to_s.split(".").first
  end

  def resolve_patches
    return [] unless custom_config["patches"]

    custom_config["patches"].filter_map do |patch_ref|
      case patch_ref
      when String
        resolve_registry_patch(patch_ref)
      when Hash
        name = patch_ref.keys.first
        spec = BuildConfig.resolve_versioned(patch_ref[name], major_version)
        if spec.nil?
          puts "  Skipping #{name} (not configured for Emacs #{major_version})"
          next
        end
        odie "External patch '#{name}' requires 'url' and 'sha256'" unless spec["url"] && spec["sha256"]
        url = spec["url"]
        if local_path?(url)
          resolved = resolve_local_path(url)
          odie "Local patch file not found: #{resolved}" unless File.exist?(resolved)
          { name: name, path: resolved, sha256: spec["sha256"], type: "local" }
        else
          { name: name, url: url, sha256: spec["sha256"], type: "external" }
        end
      else
        odie "Invalid patch specification: #{patch_ref}"
      end
    end
  end

  def resolve_registry_patch(name)
    info = registry.dig("patches", name)
    odie "Unknown community patch: #{name}\nCheck community/registry.json for available patches" unless info

    patch_dir = "#{formula_root}/community/#{info['directory']}"
    metadata_file = "#{patch_dir}/metadata.json"
    odie "Missing metadata for patch: #{name}" unless File.exist?(metadata_file)

    metadata = JSON.parse(File.read(metadata_file))

    emacs_ver = version.to_s.split(".").first
    unless metadata["compatibility"]["emacs_versions"].include?(emacs_ver)
      maintainer_str = format_maintainer(metadata["maintainer"]) || "Unknown"
      odie <<~ERROR
        Patch '#{name}' does not support Emacs #{emacs_ver}
        Supported versions: #{metadata["compatibility"]["emacs_versions"].join(", ")}
        Maintainer: #{maintainer_str}
      ERROR
    end

    patch_file = "#{patch_dir}/emacs-#{emacs_ver}.patch"
    odie "Missing patch file: #{patch_file}" unless File.exist?(patch_file)

    { name: name, path: patch_file, type: "community", metadata: metadata }
  end

  def local_path?(url)
    url.start_with?("/", "./", "../", "~")
  end

  def resolve_local_path(path)
    real_home = Etc.getpwuid.dir
    expanded = path.sub(/\A~/, real_home)
    if expanded.start_with?("/")
      expanded
    else
      config_dir = File.dirname(custom_config_source || "#{real_home}/.config/emacs-plus/build.yml")
      File.expand_path(expanded, config_dir)
    end
  end

  def resolve_icon
    icon_ref = BuildConfig.resolve_versioned(custom_config["icon"], major_version)
    return nil unless icon_ref

    case icon_ref
    when String
      resolve_registry_icon(icon_ref)
    when Hash
      odie "External icon requires 'url' and 'sha256'" unless icon_ref["url"] && icon_ref["sha256"]
      { url: icon_ref["url"], sha256: icon_ref["sha256"], type: "external" }
    else
      odie "Invalid icon specification"
    end
  end

  def resolve_registry_icon(name)
    info = registry.dig("icons", name)
    odie "Unknown icon: #{name}\nCheck community/registry.json for available icons" unless info

    icon_dir = "#{formula_root}/community/#{info['directory']}"
    icon_file = "#{icon_dir}/icon.icns"
    odie "Missing icon file: #{icon_file}" unless File.exist?(icon_file)

    metadata_file = "#{icon_dir}/metadata.json"
    metadata = File.exist?(metadata_file) ? JSON.parse(File.read(metadata_file)) : {}

    # Check for Tahoe Assets.car (macOS 26+)
    assets_car = "#{icon_dir}/Assets.car"
    tahoe_path = File.exist?(assets_car) ? assets_car : nil

    { name: name, path: icon_file, tahoe_path: tahoe_path, type: "community", metadata: metadata }
  end

  def check_icon_compatibility
    # Check if icon is configured for non-Cocoa builds
    return if (build.with? "cocoa") && (build.without? "x11")

    # Check for icon in build.yml config (resolved for this version, so a
    # version map that has no icon for this build does not trigger the error)
    if BuildConfig.resolve_versioned(custom_config["icon"], major_version)
      odie "Icon configuration in build.yml is not compatible with --with-x11 or --without-cocoa. " \
           "These build configurations do not produce Emacs.app."
    end
  end

  def check_pinned_revision(version)
    # Check for revision from build.yml config
    config = custom_config
    if config["revision"]
      revision = BuildConfig.resolve_versioned(config["revision"], version)

      if revision
        ohai "Building from pinned revision (via build.yml)"
        puts "  Revision: #{revision}"
        puts "  To use the latest commit, remove 'revision' from your build.yml"
        puts
        return
      end
    end

    # Check for revision from environment variable (deprecated)
    env_var = "HOMEBREW_EMACS_PLUS_#{version}_REVISION"
    revision = ENV[env_var]
    return unless revision

    opoo "Building from pinned revision via #{env_var}"
    puts "  Revision: #{revision}"
    puts
    puts "  WARNING: Environment variable configuration is deprecated."
    puts "  Please migrate to build.yml by adding:"
    puts
    puts "    revision:"
    puts "      \"#{version}\": #{revision}"
    puts
    puts "  to ~/.config/emacs-plus/build.yml, then unset the variable:"
    puts "    unset #{env_var}"
    puts
  end

  def validate_custom_config
    config = custom_config
    return if config.empty?

    # BuildConfig already validated syntax and types during load_config
    # Here we do additional formula-specific validation (e.g., icon exists in registry)
    errors = []

    # Validate icon exists in registry (string references, including
    # string values inside a version map)
    icon_names = if BuildConfig.version_map?(config["icon"])
      config["icon"].values.grep(String)
    elsif config["icon"].is_a?(String)
      [config["icon"]]
    else
      []
    end
    icon_names.each do |name|
      unless registry.dig("icons", name)
        errors << "Unknown icon '#{name}'. Check community/registry.json for available icons."
      end
    end

    # Validate patches exist in registry (if they're string references)
    if config["patches"].is_a?(Array)
      config["patches"].each do |patch_ref|
        next unless patch_ref.is_a?(String)
        unless registry.dig("patches", patch_ref)
          errors << "Unknown patch '#{patch_ref}'. Check community/registry.json for available patches."
        end
      end
    end

    unless errors.empty?
      error_msg = "build.yml validation failed:\n" + errors.map { |e| "  - #{e}" }.join("\n")
      raise error_msg
    end

    ohai "Build config validated successfully"
  end

  def apply_custom_patches
    ohai "Checking for custom patches..."
    patches = resolve_patches
    if patches.empty?
      puts "  No custom patches configured"
      return
    end

    require 'digest'
    require 'tempfile'

    ohai "Applying custom patches"
    patches.each do |patch|
      puts "  - #{patch[:name]} (#{patch[:type]})"

      if patch[:type] == "community"
        maintainer_str = format_maintainer(patch[:metadata]&.dig("maintainer"))
        puts "    Maintainer: #{maintainer_str}" if maintainer_str
        apply_patch_file(patch[:name], patch[:path], "community")
      elsif patch[:type] == "local"
        actual_sha = Digest::SHA256.file(patch[:path]).hexdigest
        if actual_sha != patch[:sha256]
          odie <<~ERROR
            SHA256 mismatch for local patch: #{patch[:name]}
            Expected: #{patch[:sha256]}
            Actual:   #{actual_sha}
          ERROR
        end
        apply_patch_file(patch[:name], patch[:path], "local")
      else
        # External: download with curl, verify SHA256
        tmpfile = Tempfile.new(["patch-#{patch[:name]}-", ".patch"])
        system "curl", "-fsSL", "-o", tmpfile.path, patch[:url]
        odie "Failed to download external patch: #{patch[:name]}" unless $?.success?

        actual_sha = Digest::SHA256.file(tmpfile.path).hexdigest
        if actual_sha != patch[:sha256]
          odie <<~ERROR
            SHA256 mismatch for external patch: #{patch[:name]}
            Expected: #{patch[:sha256]}
            Actual:   #{actual_sha}
          ERROR
        end

        apply_patch_file(patch[:name], tmpfile.path, "external")
        tmpfile.unlink
      end
    end
  end

  # Apply a patch without ever prompting. A bare `patch` asks "Assume -R?"
  # when the patch is already applied (e.g. merged upstream), which hangs
  # the build since the prompt goes to the log, not the terminal.
  def apply_patch_file(name, path, kind)
    if quiet_system "patch", "-p1", "-N", "-t", "--dry-run", "-i", path
      system "patch", "-p1", "-N", "-t", "-i", path
      odie "Failed to apply #{kind} patch: #{name}" unless $?.success?
    elsif quiet_system "patch", "-p1", "-R", "-t", "--dry-run", "-i", path
      opoo "Skipping #{kind} patch #{name}: it is already applied (probably merged upstream). Consider removing it from build.yml."
    else
      odie "Failed to apply #{kind} patch: #{name} (does not apply cleanly to this source)"
    end
  end

  def apply_custom_icon(icons_dir)
    icon = resolve_icon
    return unless icon

    require 'digest'
    require 'tempfile'
    require 'fileutils'

    ohai "Applying custom icon: #{icon[:name] || 'external'}"

    target_icon = "#{icons_dir}/Emacs.icns"

    case icon[:type]
    when "community", "legacy"
      maintainer_str = format_maintainer(icon[:metadata]&.dig("maintainer"))
      puts "  Maintainer: #{maintainer_str}" if maintainer_str
      puts "  Copying #{icon[:path]} -> #{target_icon}"
      FileUtils.rm_f(target_icon)
      FileUtils.cp(icon[:path], target_icon)

      # Copy Tahoe Assets.car if available (macOS 26+)
      if icon[:tahoe_path]
        target_assets = "#{icons_dir}/Assets.car"
        puts "  Copying #{icon[:tahoe_path]} -> #{target_assets} (Tahoe)"
        FileUtils.rm_f(target_assets)
        FileUtils.cp(icon[:tahoe_path], target_assets)

        # Set CFBundleIconName in plist for Tahoe icon selection
        # Icon name comes from metadata, defaults to "Emacs"
        tahoe_icon_name = icon[:metadata]&.dig("tahoe_icon_name") || "Emacs"
        plist_path = File.expand_path("../Info.plist", icons_dir)
        if File.exist?(plist_path)
          puts "  Setting CFBundleIconName = #{tahoe_icon_name}"
          system "/usr/libexec/PlistBuddy -c 'Delete :CFBundleIconName' '#{plist_path}' 2>/dev/null || true"
          system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleIconName string #{tahoe_icon_name}", plist_path
        end
      end
    when "external"
      # External: download with curl, verify SHA256
      tmpfile = Tempfile.new(["icon-", ".icns"])
      system "curl", "-fsSL", "-o", tmpfile.path, icon[:url]
      odie "Failed to download external icon" unless $?.success?

      actual_sha = Digest::SHA256.file(tmpfile.path).hexdigest
      if actual_sha != icon[:sha256]
        odie <<~ERROR
          SHA256 mismatch for external icon
          Expected: #{icon[:sha256]}
          Actual:   #{actual_sha}
        ERROR
      end

      FileUtils.rm_f(target_icon)
      FileUtils.cp(tmpfile.path, target_icon)
      tmpfile.unlink
    else
      odie "Unknown icon type: #{icon[:type]}"
    end
    puts "  Icon applied successfully"
  end

  # post_install_steps can only run a literal command and knows nothing about
  # the tap checkout, so `install` leaves a launcher in libexec that execs
  # scripts/formula-postinstall from the checkout this formula was loaded
  # from: the tap, or the local checkout in HOMEBREW_EMACS_PLUS_MODE=local.
  # Running from the checkout rather than from a copy in the keg keeps
  # `brew postinstall` picking up the current Library/ and community/ files,
  # the way post_install did.
  def install_postinstall_launcher
    libexec.mkpath
    launcher = libexec/"emacs-plus-postinstall"
    launcher.write <<~EOS
      #!/bin/bash
      # Written by the emacs-plus formula for post_install_steps.
      exec "#{formula_root}/scripts/formula-postinstall" "$@"
    EOS
    launcher.chmod 0755
  end

  # ============================================================
  # PATH Injection via LSEnvironment
  # ============================================================

  # Check if user PATH injection is enabled (default: true)
  def inject_path?
    config = custom_config
    !config.key?("inject_path") || config["inject_path"]
  end

  # Build the base PATH for native compilation (always included first)
  def native_comp_path
    # Use Homebrew's detected prefix
    prefix_path = HOMEBREW_PREFIX.to_s
    [
      "#{prefix_path}/bin",
      "#{prefix_path}/sbin",
      "/usr/bin",
      "/bin",
      "/usr/sbin",
      "/sbin",
    ].join(":")
  end

  # Build the full PATH value for injection
  # User PATH comes first (preserving order), native comp paths appended if missing
  def build_path
    if inject_path?
      user_path = PATH.new(ORIGINAL_PATHS).to_s
      if user_path && !user_path.empty?
        user_parts = user_path.split(':')
        native_parts = native_comp_path.split(':')
        missing_native = native_parts.reject { |p| user_parts.include?(p) }
        return missing_native.empty? ? user_path : "#{user_path}:#{missing_native.join(':')}"
      end
    end
    native_comp_path
  end

  # Find the versioned gcc driver (gcc-16 etc.) under the gcc opt prefix.
  # Returns nil when the gcc formula is not installed.
  def find_gcc_executable
    Dir.glob("#{HOMEBREW_PREFIX}/opt/gcc/bin/gcc-*")
       .select { |p| File.basename(p).match?(/\Agcc-\d+\z/) && File.executable?(p) }
       .max_by { |p| File.basename(p).delete_prefix("gcc-").to_i }
  end

  # Find the directory containing libemutls_w.a
  #
  # Ask gcc itself via -print-file-name: that is the mechanism the
  # libgccjit driver uses internally, so it is authoritative. A Cellar-wide
  # glob can pick a stale directory when multiple gcc versions are
  # installed (PR #963 fixed the same nondeterminism in CI); it remains
  # only as a last-resort fallback.
  def find_emutls_dir
    if (gcc = find_gcc_executable)
      path = IO.popen([gcc, "-print-file-name=libemutls_w.a"], err: File::NULL, &:read).strip
      # gcc echoes the bare name back when it cannot find the file;
      # expand_path drops the bin/../lib indirection gcc reports
      return File.expand_path(File.dirname(path)) if path.include?("/") && File.file?(path)
    end

    gcc_cellar = "#{HOMEBREW_PREFIX}/Cellar/gcc"
    return nil unless File.directory?(gcc_cellar)

    emutls_files = Dir.glob("#{gcc_cellar}/**/libemutls_w.a")
    return nil if emutls_files.empty?

    File.dirname(emutls_files.first)
  end

  # Build LIBRARY_PATH for native compilation
  # Mirrors the LIBRARY_PATH built in build-app.yml (PR #963)
  def build_library_path
    paths = []

    # Add emutls directory (critical for native compilation)
    emutls_dir = find_emutls_dir
    paths << emutls_dir if emutls_dir

    # Add gcc and libgccjit library directories
    paths << "#{HOMEBREW_PREFIX}/lib/gcc/current"
    paths << "#{HOMEBREW_PREFIX}/opt/libgccjit/lib/gcc/current"
    paths << "#{HOMEBREW_PREFIX}/lib"

    paths.compact.join(":")
  end

  # Write lisp/site-init.el into the source tree. Emacs loads it while
  # dumping, so the native-comp driver options it sets up apply even with
  # -Q or --no-site-file. Must run before the build.
  def write_site_init
    ohai "Writing lisp/site-init.el (native-comp driver options)"
    File.write("lisp/site-init.el", BuildConfig.site_init_el(HOMEBREW_PREFIX))
  end

  def inject_emacs_plus_site_lisp(major_version)
    # Install to Homebrew's shared site-lisp directory
    # Emacs looks here for site-start.el at startup
    site_lisp_dir = "#{share}/emacs/site-lisp"

    ohai "Creating Emacs Plus site-lisp with ns-emacs-plus-version = #{major_version}"

    # Create site-lisp directory
    FileUtils.mkdir_p(site_lisp_dir)

    # Create site-start.el with the version variable and PATH injection code
    File.open("#{site_lisp_dir}/site-start.el", "w") do |f|
      f.write <<~EOS
        ;;; site-start.el --- Emacs Plus site initialization -*- lexical-binding: t -*-

        ;; This file is automatically generated by emacs-plus.
        ;; It defines variables to identify this as an Emacs Plus build.

        (defconst ns-emacs-plus-version #{major_version}
          "Major version of Emacs Plus that built this Emacs.
        This can be used to detect Emacs Plus in your init.el:

          (when (bound-and-true-p ns-emacs-plus-version)
            ;; Emacs Plus specific configuration
            )")

        ;; PATH injection via EMACS_PLUS_PATH
        ;; macOS blocks PATH in LSEnvironment for security reasons, so we store
        ;; the desired PATH in EMACS_PLUS_PATH and apply it here at startup.
        (defconst ns-emacs-plus-injected-path
          (not (null (getenv "EMACS_PLUS_PATH")))
          "Non-nil if PATH was injected by Emacs Plus at install time.
        When this is t, you can skip exec-path-from-shell-initialize:

          (unless (bound-and-true-p ns-emacs-plus-injected-path)
            (exec-path-from-shell-initialize))")

        (when-let ((emacs-plus-path (getenv "EMACS_PLUS_PATH")))
          ;; Set exec-path for Emacs to find executables
          (setq exec-path (append (split-string emacs-plus-path ":" t)
                                  (list exec-directory)))
          ;; Set PATH in process-environment for subprocesses
          (setenv "PATH" emacs-plus-path))

        (provide 'emacs-plus)

        ;;; site-start.el ends here
      EOS
    end
  end

  def inject_path
    app = "#{prefix}/Emacs.app"
    plist = "#{app}/Contents/Info.plist"

    if inject_path?
      ohai "Injecting native compilation environment and user PATH into #{app}"
    else
      ohai "Injecting native compilation environment into #{app}"
    end

    # Add LSEnvironment dict
    system("/usr/libexec/PlistBuddy", "-c", "Add :LSEnvironment dict", plist)

    # EMACS_PLUS_PATH: Only set when inject_path is enabled
    # macOS blocks PATH in LSEnvironment for security reasons, so we use
    # a custom env var that site-start.el reads to set exec-path and PATH
    if inject_path?
      path = build_path
      puts "EMACS_PLUS_PATH value:"
      path.split(':').each { |p| puts "  #{p}" }
      system("/usr/libexec/PlistBuddy", "-c", "Add :LSEnvironment:EMACS_PLUS_PATH string '#{path}'", plist)
    end

    # LIBRARY_PATH: set for native compilation so the libgccjit linker can
    # find libemutls_w.a when Emacs is launched from the GUI, where the
    # user's shell environment is absent.
    #
    # We intentionally do NOT inject CC. Emacs native compilation never reads
    # CC (libgccjit resolves its driver via PATH/GCC_EXEC_PREFIX), so setting
    # it had no effect on compilation while leaking gcc-NN into every child
    # process spawned by GUI Emacs (terminals, M-x compile, eshell), breaking
    # builds that expect clang. See issue #939.
    library_path = build_library_path
    unless library_path.empty?
      system("/usr/libexec/PlistBuddy", "-c", "Add :LSEnvironment:LIBRARY_PATH string '#{library_path}'", plist)
    end

    # Touch the app to update LaunchServices cache
    system("touch", app)
  end

  def print_env
    ohai "Environment"
    ["CC",
     "CXX",
     "OBJC",
     "OBJCXX",
     "CFLAGS",
     "CXXFLAGS",
     "CPPFLAGS",
     "LDFLAGS",
     "SDKROOT",
     "MAKEFLAGS",
     "CMAKE_PREFIX_PATH",
     "CMAKE_FRAMEWORK_PATH",
     "PKG_CONFIG_PATH",
     "PKG_CONFIG_LIBDIR",
     "HOMEBREW_GIT",
     "ACLOCAL_PATH",
     "PATH",
     "CPATH",
    ].each { |key|
      puts "#{key}: #{ENV[key]}"
    }
  end

  # Inject Emacs Plus customizations into Emacs.app Info.plist: usage
  # descriptions for the class-based TCC privacy services and AutoFill
  # opt-out. See Library/PlistExtras.rb for what is declared and why.
  def inject_plist_extras
    ohai "Injecting Info.plist extras"
    app = "#{prefix}/Emacs.app"
    plist = "#{app}/Contents/Info.plist"

    failed = PlistExtras.set_usage_descriptions(plist)
    opoo "Could not declare usage descriptions: #{failed.join(", ")}" unless failed.empty?

    # Prevent macOS from heuristically offering one-time-code AutoFill in Emacs text fields
    plist_set plist, "NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac", "bool", true

    system "touch '#{app}'"
  end

  # Helper method to add or set a plist key (handles both cases)
  def plist_set(plist, key, type, value)
    opoo "Could not set #{key} in #{plist}" unless PlistExtras.set(plist, key, type, value)
  end

  # Escape a string for embedding in an AppleScript double-quoted string
  # that will be passed to `do shell script` with single-quoted arguments.
  #
  # The escaping handles two layers:
  # 1. Shell: single quotes need '\'' idiom (end quote, escaped quote, start quote)
  # 2. AppleScript: backslashes and double quotes need escaping in double-quoted strings
  #
  # Example: PATH /usr/bin:/a'b becomes /usr/bin:/a'\\''b in the AppleScript source,
  # which AppleScript parses as /usr/bin:/a'\''b, which shell interprets correctly.
  #
  # Note: We use block form for gsub to avoid special meaning of \& and \' in
  # replacement strings (which would cause incorrect substitutions).
  def self.escape_for_applescript_shell(str)
    # First escape single quotes for shell: ' -> '\''
    shell_escaped = str.to_s.gsub("'") { "'\\''" }
    # Then escape backslashes and double quotes for AppleScript: \ -> \\, " -> \"
    shell_escaped.gsub('\\') { '\\\\' }.gsub('"') { '\\"' }
  end

  # Instance method wrapper for convenience
  def escape_for_applescript_shell(str)
    self.class.escape_for_applescript_shell(str)
  end

  def create_emacs_client_app(icons_dir)
    ohai "Creating Emacs Client.app"

    # Prepare PATH for injection into AppleScript (see escape_for_applescript_shell)
    # Use the same build_path logic as inject_path for consistency
    escaped_path = escape_for_applescript_shell(build_path)

    # Create AppleScript source. emacsclient is called through opt_prefix:
    # upgrades replace the versioned keg path, and a copy of the app in
    # /Applications would otherwise point at a keg that no longer exists.
    client_script = buildpath/"emacs-client.applescript"
    client_script.write <<~EOS
      -- Emacs Client AppleScript Application
      -- Handles opening files from Finder, drag-and-drop, and launching from Spotlight/Dock

      on open theDropped
        repeat with oneDrop in theDropped
          set dropPath to quoted form of POSIX path of oneDrop
          try
            do shell script "PATH='#{escaped_path}' #{opt_prefix}/bin/emacsclient -c -a '' -n " & dropPath
          end try
        end repeat
        my activateEmacs()
      end open

      -- Handle launch without files (from Spotlight, Dock, or Finder)
      on run
        try
          do shell script "PATH='#{escaped_path}' #{opt_prefix}/bin/emacsclient -c -a '' -n"
        end try
        my activateEmacs()
      end run

      -- Handle org-protocol:// URLs (for org-capture, org-roam, etc.)
      -- -r reuses the current frame and creates one only if the daemon has none
      on open location this_URL
        try
          do shell script "PATH='#{escaped_path}' #{opt_prefix}/bin/emacsclient -r -a '' -n " & quoted form of this_URL
        end try
        my activateEmacs()
      end open location

      -- Bring the running Emacs to the front. `open -a Emacs` would pick an
      -- Emacs.app by name and could start a second Emacs next to the daemon.
      -- The id is kept in a variable so osacompile does not look the app up
      -- at compile time, when Emacs.app may not be installed yet.
      on activateEmacs()
        set emacsId to "org.gnu.Emacs"
        try
          tell application id emacsId to activate
        end try
      end activateEmacs
    EOS

    # Compile AppleScript to application bundle
    system "osacompile", "-o", buildpath/"nextstep/Emacs Client.app", client_script

    # Update Info.plist with proper metadata
    client_plist = buildpath/"nextstep/Emacs Client.app/Contents/Info.plist"
    plist_set client_plist, "CFBundleIdentifier", "string", "org.gnu.EmacsClient"
    plist_set client_plist, "CFBundleName", "string", "Emacs Client"
    plist_set client_plist, "CFBundleDisplayName", "string", "Emacs Client"
    plist_set client_plist, "CFBundleGetInfoString", "string", "Emacs Client #{version}"
    plist_set client_plist, "CFBundleVersion", "string", "#{version}"
    plist_set client_plist, "CFBundleShortVersionString", "string", "#{version}"
    plist_set client_plist, "LSApplicationCategoryType", "string", "public.app-category.productivity"
    plist_set client_plist, "NSHumanReadableCopyright", "string", "Copyright © 1989-#{Time.now.year} Free Software Foundation, Inc."

    # Add document types for file associations
    # CFBundleDocumentTypes might already exist from osacompile, delete and recreate
    system "/usr/libexec/PlistBuddy -c 'Delete :CFBundleDocumentTypes' '#{client_plist}' 2>/dev/null || true"
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes array", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0 dict", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0:CFBundleTypeRole string Editor", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0:CFBundleTypeName string 'Text Document'", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0:LSItemContentTypes array", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0:LSItemContentTypes:0 string public.text", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0:LSItemContentTypes:1 string public.plain-text", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0:LSItemContentTypes:2 string public.source-code", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0:LSItemContentTypes:3 string public.script", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0:LSItemContentTypes:4 string public.shell-script", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleDocumentTypes:0:LSItemContentTypes:5 string public.data", client_plist

    # Register org-protocol URL scheme for org-capture, org-roam, etc.
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleURLTypes array", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleURLTypes:0 dict", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleURLTypes:0:CFBundleURLName string 'Org Protocol'", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleURLTypes:0:CFBundleURLSchemes array", client_plist
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string org-protocol", client_plist

    # Install custom icon (replace osacompile's default droplet icon)
    client_resources_dir = buildpath/"nextstep/Emacs Client.app/Contents/Resources"

    # Use a simple filename without spaces to avoid quoting issues
    system "cp", icons_dir/"Emacs.icns", client_resources_dir/"applet.icns"

    # Remove default droplet resources created by osacompile
    system "rm", "-f", client_resources_dir/"droplet.icns"
    system "rm", "-f", client_resources_dir/"droplet.rsrc"

    # Handle Assets.car for macOS 26+ (Tahoe)
    # On Tahoe, the system prioritizes icon images from Assets.car over .icns files
    system "rm", "-f", client_resources_dir/"Assets.car"
    # If we have a custom Tahoe icon, copy it; otherwise the removal ensures .icns is used
    if File.exist?(icons_dir/"Assets.car")
      system "cp", icons_dir/"Assets.car", client_resources_dir/"Assets.car"
      # Set CFBundleIconName to match the icon name in Assets.car (defaults to "Emacs")
      icon = resolve_icon
      tahoe_icon_name = icon&.dig(:metadata, "tahoe_icon_name") || "Emacs"
      system "/usr/libexec/PlistBuddy -c 'Delete :CFBundleIconName' '#{client_plist}' 2>/dev/null || true"
      system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleIconName string #{tahoe_icon_name}", client_plist
    end

    # Set icon file reference (use simple name without spaces)
    # Try Delete first in case osacompile set it, then Add
    system "/usr/libexec/PlistBuddy -c 'Delete :CFBundleIconFile' '#{client_plist}' 2>/dev/null || true"
    system "/usr/libexec/PlistBuddy", "-c", "Add :CFBundleIconFile string applet", client_plist

    # Verify the icon was set correctly
    icon_check = `/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' '#{client_plist}' 2>&1`.strip
    ohai "Emacs Client.app icon set to: #{icon_check}"
  end
end
