const path = require('node:path');
const { reportSuccess } = require('../src/reading-monitor');

reportSuccess(path.resolve(process.argv[2] || 'data'))
  .then(result => console.log('Reading monitor:', result))
  .catch(error => { console.error(error.message); process.exitCode = 1; });
