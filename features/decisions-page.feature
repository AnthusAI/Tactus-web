Feature: The site documents decision models

  Scenario: A reader finds the decisions page from the navigation
    Given a visitor opens the Learn More menu
    When they choose "Decisions"
    Then they see the decisions page with a runnable hello world example
    And the page explains when to use a Decision, an Agent or Classify

  Scenario: A reader learns how to handle an unsure verdict
    Given a visitor opens the decisions page
    Then they see the three question types, their answer fields and their thresholds
    And they see that "unsure" is its own verdict and is not a pass

  Scenario: A reader learns how a decision guards an action
    Given a visitor opens the policy page
    When they follow the link to decisions
    Then they see the "send_only_after_a_passed_check" rule
    And they see that policy records a decision's answers and never its evidence

  Scenario: An agent finds decisions in llms.txt
    Given an agent fetches "/llms.txt"
    Then it finds the Decision primitive section with the canonical declaration
    And the section says question.box and images are not available yet
