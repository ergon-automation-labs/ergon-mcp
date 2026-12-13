defmodule BotArmyMcp.NATS.ConsumerRefusalTest do
  @moduledoc """
  The one door on this bot that answered a missing field in its own words.

  `bot_army.mcp.tools.execute` said `"missing tool name" :bad_request` — a sentence naming no
  field, under a code that means "the request was malformed" rather than "you forgot one".
  Now the row is in `@requires` and the refusal is the fleet's: `code: "missing_fields"`, a
  `missing` list naming `tool`, and the `origin` the consumer already recorded inside
  `Tracing.with_consumer_span`.
  """
  use ExUnit.Case, async: true

  alias BotArmyMcp.NATS.Consumer

  defp refusal(subject, params) do
    subject |> Consumer.refuse_missing(params) |> Jason.decode!()
  end

  describe "a request that names no tool is refused by name" do
    test "bot_army.mcp.tools.execute names the field it was not given" do
      body = refusal("bot_army.mcp.tools.execute", %{})

      assert body["ok"] == false
      assert body["code"] == "missing_fields"
      assert body["missing"] == ["tool"]
      assert body["error"] == "bot_army.mcp.tools.execute needs tool; missing: tool"
    end

    test "a blank or whitespace tool name is missing, not a tool" do
      for value <- ["", "   ", "\n\t"] do
        body = refusal("bot_army.mcp.tools.execute", %{"tool" => value})

        assert body["code"] == "missing_fields", "tool #{inspect(value)} was accepted"
        assert body["missing"] == ["tool"]
      end
    end
  end

  describe "the refusal says who asked" do
    test "an undeclared sender is null, never a guess" do
      assert refusal("bot_army.mcp.tools.execute", %{})["origin"] == %{
               "bot" => nil,
               "node" => nil
             }
    end

    test "a sender the consumer already recorded is named" do
      BotArmyLibraryRuntime.Correlation.remember([
        {"x-source-bot", "claude-bridge"},
        {"x-source-node", "air"}
      ])

      on_exit(fn -> BotArmyLibraryRuntime.Correlation.remember([]) end)

      assert refusal("bot_army.mcp.tools.execute", %{})["origin"] == %{
               "bot" => "claude-bridge",
               "node" => "air"
             }
    end
  end
end
