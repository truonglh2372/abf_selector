require 'sketchup.rb'
require 'extensions.rb'

module GG; module ABFSelector
  EXT_NAME = 'GG ABF Selector'.freeze
  base = File.dirname(__FILE__)
  ext_path = File.join(base, 'GG_ABF_Selector', 'loader.rb') # ABSOLUTE
  ext = SketchupExtension.new(EXT_NAME, ext_path)
  ext.description = 'ABF selector with HUD & context menu.'
  ext.version     = '1.8.0'
  ext.creator     = 'truongle - htr.lee@gmail.com'
  Sketchup.register_extension(ext, true)
end; end
