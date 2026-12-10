const SPECIFICATIONS_BLOCK_PATTERN = /\bSpecifications?\s*\(\s*\[\[/
const EVALUATIONS_BLOCK_PATTERN = /\bEvaluations?\s*\(\s*\[\[/

function hasSpecificationsBlock(code) {
  return SPECIFICATIONS_BLOCK_PATTERN.test(code)
}

function hasEvaluationsBlock(code) {
  return EVALUATIONS_BLOCK_PATTERN.test(code)
}

module.exports = { hasSpecificationsBlock, hasEvaluationsBlock }
