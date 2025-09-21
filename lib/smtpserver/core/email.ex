defmodule Smtpserver.Core.Email do
  @moduledoc """
  Email data structure for core business logic.
  Pure data structure - no side effects.
  """

  @type t :: %__MODULE__{
          id: String.t(),
          from: String.t(),
          to: [String.t()],
          data: String.t(),
          received_at: DateTime.t()
        }

  defstruct [:id, :from, :to, :data, :received_at]

  @spec new(String.t(), [String.t()], String.t()) :: t()
  def new(from, to, data) do
    %__MODULE__{
      id: generate_id(),
      from: from,
      to: to,
      data: data,
      received_at: DateTime.utc_now()
    }
  end

  @spec from_session(Smtpserver.Core.SmtpSession.session(), String.t()) :: t()
  def from_session(session, data) do
    new(session.mail_from, session.rcpt_to, data)
  end

  @spec valid?(t()) :: boolean()
  def valid?(%__MODULE__{id: id, from: from, to: [_ | _], data: data, received_at: %DateTime{}})
      when is_binary(id) and id != "" and
             is_binary(from) and from != "" and
             is_binary(data) and data != "" do
    true
  end

  def valid?(_), do: false

  @spec generate_id() :: String.t()
  defp generate_id do
    UUID.uuid4()
  end
end
