const fs = require("fs");
const path = require("path");

const TD_DIRECTORY = "/wot/things";

const validName = name => typeof name === "string" && /^[a-z][A-Za-z0-9_]*$/.test(name);

function loadTDs() {
    const registry = Object.create(null);
    const ids = new Set();

    if (!fs.existsSync(TD_DIRECTORY)) {
        throw new Error("[WoT] TD directory not found: " + TD_DIRECTORY);
    }

    const files = fs.readdirSync(TD_DIRECTORY).sort();

    for (const file of files) {
        if (!file.endsWith(".td.json")) continue;

        let td;
        try {
            td = JSON.parse(fs.readFileSync(path.join(TD_DIRECTORY, file), "utf8"));
        } catch (error) {
            throw new Error("[WoT] Cannot read TD " + file + ": " + error.message);
        }
        const fileId = file.replace(/\.td\.json$/, "");

        if (!td || typeof td !== "object" || Array.isArray(td) || !td["@context"] || typeof td.id !== "string" || td.id.trim() === "" || td.id !== td.id.trim() || !validName(td.title)) {
            throw new Error("[WoT] Invalid TD identity/structure: " + file);
        }

        // The local name used by Java and Node-RED must agree.
        const thingId = td.title;
        if (fileId !== thingId) {
            throw new Error("[WoT] Filename/title mismatch: " + file + " (title=" + thingId + ")");
        }

        if (Object.prototype.hasOwnProperty.call(registry, thingId)) {
            throw new Error("[WoT] Duplicate local Thing identifier: " + thingId);
        }
        if (ids.has(td.id)) {
            throw new Error("[WoT] Duplicate TD id: " + td.id);
        }

        ids.add(td.id);
        registry[thingId] = td;
        console.log("[WoT] TD loaded: " + thingId);
    }

    console.log("[WoT] Total TDs loaded: " + Object.keys(registry).length);
    return registry;
}

module.exports = loadTDs();