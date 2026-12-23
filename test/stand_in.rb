# Replaces a method of an object for the length of a block, without the warning on a method that is defined again.
module StandIn
  def with_method(object, name, replacement)
    real = object.method(name)
    define(object, name, replacement)
    yield real
  ensure
    define(object, name, real)
  end

  private

  def define(object, name, body)
    verbose, $VERBOSE = $VERBOSE, nil
    object.define_singleton_method(name, body)
  ensure
    $VERBOSE = verbose
  end
end
