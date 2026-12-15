const { aliases } = require('../helpers/aliases');

// Loaded by tools that resolve imports like the build (ESLint, dependency-cruiser),
// so keep it free of entries and plugins.
const resolve = {
  extensions: ['.mjs', '.js', '.ts'], // OC Change: oc-pages is written in TypeScript
  alias: { ...aliases },
};

module.exports = { resolve };
