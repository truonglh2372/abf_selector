# encoding: UTF-8
require 'sketchup.rb'
require 'fileutils'
require 'set'

module GG; module ABFSelector; module Bootstrap
  extend self

  BASE_DIR  = __dir__
  VER_MM    = RUBY_VERSION.split('.')[0,2].join('.')  # "2.7", "3.2", ...

  SUBDIR_NAME = 'GG_ABF_Selector'
  SRC_DIR     = File.join(BASE_DIR, SUBDIR_NAME)
  RBC_DIR     = File.join(BASE_DIR, 'rbc', VER_MM)

  FILE_LIST = %w[constants prefs helpers color_dialog hud tool context_menu].freeze
  FORCE_REBUILD = (ENV['GG_ABF_REBUILD'].to_s == '1')

  def src_path_for(name)
    a = File.join(SRC_DIR, "#{name}.rb")
    b = File.join(BASE_DIR, "#{name}.rb")
    return a if File.exist?(a)
    return b if File.exist?(b)
    nil
  end

  def rbc_path_for(name) File.join(RBC_DIR, "#{name}.rbc") end
  def needs_rebuild?(src, rbc)
    return true if FORCE_REBUILD
    return true unless File.exist?(rbc)
    File.mtime(src) > File.mtime(rbc)
  rescue
    true
  end

  def build_child!(name)
    src = src_path_for(name) or raise LoadError, "Missing source: #{name}.rb (#{SUBDIR_NAME}/ or #{BASE_DIR})"
    rbc = rbc_path_for(name)
    if needs_rebuild?(src, rbc)
      FileUtils.mkdir_p(File.dirname(rbc))
      bin = RubyVM::InstructionSequence.compile_file(src).to_binary
      File.binwrite(rbc, bin)
      warn "[GG_ABF bootstrap] built #{name}.rbc -> #{rbc}"
    else
      warn "[GG_ABF bootstrap] up-to-date #{name}.rbc"
    end
  end

  def build_all!
    warn "[GG_ABF bootstrap] RUBY #{RUBY_VERSION} (#{RUBY_PLATFORM})"
    warn "[GG_ABF bootstrap] BASE_DIR=#{BASE_DIR}"
    warn "[GG_ABF bootstrap] SRC_DIR=#{SRC_DIR} | RBC_DIR=#{RBC_DIR}"
    FILE_LIST.each { |n| build_child!(n) }
  end

  def find_loader_rb
    candidates = %w[loader abf_loader gg_abf_selector_loader].map { |b| File.join(BASE_DIR, "#{b}.rb") }
    candidates.find { |p| File.exist?(p) }
  end

  def run!
    build_all!
    loader = find_loader_rb
    unless loader
      names = %w[loader.rb abf_loader.rb gg_abf_selector_loader.rb gg_abf_selector.rb].join(', ')
      raise LoadError, "GG_ABF bootstrap: không tìm thấy loader (thử: #{names}) tại #{BASE_DIR}"
    end
    warn "[GG_ABF bootstrap] requiring loader: #{loader}"
    require loader
  end
end; end; end

GG::ABFSelector::Bootstrap.run!
