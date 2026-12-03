export default {
  testMatch: ["<rootDir>/test/**/*.test.mjs"],
  extensionsToTreatAsEsm: [".ts"],
  transform: { "^.+\\.ts$": "<rootDir>/test/transform.cjs" },
};
