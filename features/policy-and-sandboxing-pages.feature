Feature: The site documents policy and the sandbox layer model

  Scenario: A reader finds the policy page from the navigation
    Given a visitor opens the Concepts menu
    When they choose "Policy"
    Then they see the policy page with a runnable hello world example
    And the page states that policy works without Docker

  Scenario: A reader learns the layers and the breaking changes
    Given a visitor opens "Sandboxing and Layers"
    Then they see the Lua sandbox, policy, optional Docker and optional sealed network layers
    And they see that lists are 1-based, the python global is removed and host-module objects need an attribute allow list
