/* Session audit trail. Purely in-memory; cleared when the session ends. */
const Audit = (function () {
  const log = [];

  function record(action, detail) {
    log.push({
      time: new Date().toISOString(),
      action: action,
      detail: detail || ""
    });
  }

  function all() {
    return log.slice();
  }

  function clear() {
    log.length = 0;
  }

  return { record, all, clear };
})();
