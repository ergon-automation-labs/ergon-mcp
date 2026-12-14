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

  describe "a tool that fails inside answers instead of vanishing" do
    # `nats_server_info` called `Gnat.info/1`, which does not exist in gnat 1.14.1. Every
    # call raised inside `handle_info/2`, so the consumer died and restarted and the caller
    # was told nothing at all. Found 2026-12-14 in the bot's own log, not by a probe.
    test "an unknown tool name is answered, and names the tool" do
      body = "no_such_tool" |> Consumer.execute() |> Jason.decode!()

      assert body["ok"] == false
      assert body["code"] == "not_found"
      assert body["error"] == "unknown tool: no_such_tool"
    end

    test "a tool whose downstream process is absent answers `tool_failed`, not silence" do
      # `registry_list_bots` asks `Publisher`, which is not started in this test app: the
      # call exits with `:noproc`. `rescue` alone would not catch that — the `catch` does.
      body = Consumer.execute("registry_list_bots") |> Jason.decode!()

      assert body["ok"] == false
      assert body["code"] == "tool_failed"
      assert body["error"] =~ "registry_list_bots"
    end

    test "a tool with no downstream at all still answers" do
      body = Consumer.execute("nats_subject_reference") |> Jason.decode!()

      assert body["ok"] == true
      assert body["data"]["reference"] =~ "gtd.>"
    end
  end
end
