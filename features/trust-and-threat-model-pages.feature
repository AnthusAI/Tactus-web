Feature: The site explains the trust model, the threat model and when not to use Tactus

  Scenario: A reader finds the trust pages from the navigation
    Given a visitor opens the Concepts menu
    Then they see "Trust Model", "Threat Model Summary" and "When to Use Tactus"

  Scenario: A reader learns what procedure code can reach
    Given a visitor opens the trust model page
    Then they see that without Docker the File primitive is confined to the procedure's folder and os.getenv returns only variables the operator allowed
    And they see that the operator widens access with allow-files and allow-env and a procedure cannot
    And they see the advice to run a procedure they do not trust in the Docker sandbox and never with no-sandbox

  Scenario: A reader sees that the default container network is not sealed
    Given a visitor opens the sandboxing page or the guardrails page
    Then the pages say the default network is bridge and that sandbox.network none seals it
    And no page claims containers are networkless by default

  Scenario: A reader learns when another tool is the better answer
    Given a visitor opens "When to Use Tactus"
    Then they see situations where Tactus is a poor fit, with a better fit for each
    And the page does not call Tactus alpha

  Scenario: A reader sees the open risks without exploit details
    Given a visitor opens the threat model summary
    Then they see the assets, the actors, the threat areas and the open risks
    And the page links to the full threat model in the Tactus repository
