# frozen_string_literal: true

module ZplCatcher
  class PrintJob
    attr_reader :attributes

    def initialize(attributes)
      @attributes = attributes.transform_keys(&:to_s)
    end

    def [](key)
      attributes[key.to_s]
    end

    def uuid
      self["uuid"]
    end

    def zpl_path
      self["zpl_path"]
    end

    def png_path
      self["png_path"]
    end

    def pdf_path
      self["pdf_path"]
    end

    def job_dir
      File.dirname(zpl_path)
    end

    def zpl_bytes
      File.binread(zpl_path)
    end

    def zpl_text
      zpl_bytes.force_encoding("UTF-8").scrub
    end

    def png?
      path = png_path
      path && !path.empty? && File.exist?(path)
    end

    def pdf?
      path = pdf_path
      path && !path.empty? && File.exist?(path)
    end

    def to_h
      attributes.dup
    end
  end
end
