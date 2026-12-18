#!/usr/bin/env ruby
# frozen_string_literal: true

# Test suite for the preamble every emacs-plus formula uses to load
# Library/EmacsBase.
#
# Homebrew loads a formula from two places: the tap checkout, and the copy it
# stores in the keg (<keg>/.brew/<name>.rb). It uses the keg copy for the
# post-install of --HEAD and --build-from-source installs. From there
# ../Library does not exist, so the preamble has to fall back to the tap.
#
# Run with: ruby tests/test_formula_bootstrap.rb

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require 'pathname'

# Mock Homebrew's Tap for testing without Homebrew
class Tap
  class << self
    attr_accessor :mock_path

    def fetch(_owner, _repo)
      new
    end
  end

  def path
    Pathname(Tap.mock_path)
  end
end

class TestFormulaBootstrap < Minitest::Test
  REPO_ROOT = File.expand_path('..', __dir__)
  FORMULAS = Dir[File.join(REPO_ROOT, 'Formula/*.rb')].sort

  def setup
    @tmpdir = Dir.mktmpdir
    $emacs_base_loaded_from = nil
  end

  def teardown
    FileUtils.rm_rf(@tmpdir)
    Tap.mock_path = nil
  end

  # Everything before the formula class: the part that loads EmacsBase
  def preamble(formula)
    File.read(formula).split(/^class /, 2).first
  end

  # A stand-in EmacsBase that records which copy got loaded
  def write_emacs_base(root)
    path = File.join(root, 'Library/EmacsBase.rb')
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "$emacs_base_loaded_from = #{path.inspect}\n")
    path
  end

  def load_preamble(formula, as:)
    FileUtils.mkdir_p(File.dirname(as))
    File.write(as, preamble(formula))
    # Homebrew evaluates formulas with module_eval(contents, path)
    Module.new.module_eval(File.read(as), as)
  end

  def test_formulas_found
    refute_empty FORMULAS
  end

  def test_loads_emacs_base_next_to_the_checkout
    FORMULAS.each do |formula|
      root = File.join(@tmpdir, "checkout-#{File.basename(formula, '.rb')}")
      tap_root = File.join(@tmpdir, "tap-#{File.basename(formula, '.rb')}")
      expected = write_emacs_base(root)
      Tap.mock_path = tap_root
      write_emacs_base(tap_root)

      load_preamble(formula, as: File.join(root, 'Formula', File.basename(formula)))

      assert_equal expected, $emacs_base_loaded_from,
                   "#{File.basename(formula)} should load EmacsBase from its own checkout"
    end
  end

  def test_falls_back_to_tap_when_loaded_from_keg
    FORMULAS.each do |formula|
      name = File.basename(formula, '.rb')
      keg = File.join(@tmpdir, "Cellar/#{name}/1.0")
      tap_root = File.join(@tmpdir, "tap-for-keg-#{name}")
      expected = write_emacs_base(tap_root)
      Tap.mock_path = tap_root

      load_preamble(formula, as: File.join(keg, '.brew', File.basename(formula)))

      assert_equal expected, $emacs_base_loaded_from,
                   "#{File.basename(formula)} should load EmacsBase from the tap when run from the keg"
    end
  end
end
