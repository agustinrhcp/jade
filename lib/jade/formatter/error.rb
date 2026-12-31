require 'jade/error'

module Jade
  module Formatter
    class LostCommentError < Jade::Error
      def initialize(entry, span, comment:)
        @comment = comment
        super(entry:, span:)
      end

      def message
        "formatting would lose the comment `#{@comment}`"
      end

      def label
        "lost here"
      end
    end

    class BrokenOutputError < Jade::Error
      def initialize(entry, cause:)
        @cause = cause
        super(entry:, span: nil)
      end

      def message
        "formatting would break the code: #{@cause.message}"
      end

      def label
        "breaks when formatted"
      end
    end
  end
end
