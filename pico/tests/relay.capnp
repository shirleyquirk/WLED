# Runs the real Worker on Cloudflare's own runtime, on this computer.
using Workerd = import "/workerd/workerd.capnp";
const config :Workerd.Config = (
  services = [(name = "main", worker = .relay)],
  sockets = [(name = "http", address = "127.0.0.1:18765", http = (), service = "main")]
);
const relay :Workerd.Worker = (
  modules = [(name = "worker.js", esModule = embed "../../relay/worker.js")],
  compatibilityDate = "2026-12-01",
  durableObjectNamespaces = [(className = "Relay", uniqueKey = "rig-test", enableSql = true)],
  durableObjectStorage = (inMemory = void),
  bindings = [
    (name = "RELAY", durableObjectNamespace = "Relay"),
    (name = "CLAUDE_KEY_SHA256", fromEnvironment = "CLAUDE_KEY_SHA256"),
    (name = "RIG_KEY_SHA256", fromEnvironment = "RIG_KEY_SHA256")]
);
