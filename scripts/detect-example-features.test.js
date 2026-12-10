const test = require("node:test")
const assert = require("node:assert")
const {
  hasSpecificationsBlock,
  hasEvaluationsBlock,
} = require("./detect-example-features")

test("detects the singular Specification block", () => {
  assert.strictEqual(hasSpecificationsBlock("Specification([[\nFeature: x\n]])"), true)
})

test("detects the plural Specifications block", () => {
  assert.strictEqual(hasSpecificationsBlock("Specifications([[\nFeature: x\n]])"), true)
})

test("ignores code without a specifications block", () => {
  assert.strictEqual(hasSpecificationsBlock("Procedure { function() end }"), false)
})

test("detects singular and plural Evaluation blocks", () => {
  assert.strictEqual(hasEvaluationsBlock("Evaluation([[\n]])"), true)
  assert.strictEqual(hasEvaluationsBlock("Evaluations([[\n]])"), true)
  assert.strictEqual(hasEvaluationsBlock("Procedure {}"), false)
})
