module Dkey
  # #call wraps StandardError in Failure. #call! raises the failure but returns
  # the Success unchanged; use .value! to extract the value.
  module Operation
    def self.included(base)
      base.include Dry::Monads[:result]
      base.prepend(Call)
    end

    module Call
      def call(*, **, &)
        super
      rescue StandardError => e
        Failure(e)
      end
    end

    def call!(...)
      result = call(...)
      raise result.failure if result.failure?

      result
    end

    private

    def argument!(message)
      raise Dkey::ArgumentError, message
    end
  end
end
