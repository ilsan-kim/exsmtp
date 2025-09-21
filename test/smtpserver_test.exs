defmodule SmtpserverTest do
  use ExUnit.Case
  doctest Smtpserver

  test "greets the world" do
    assert Smtpserver.hello() == :world
  end
end
