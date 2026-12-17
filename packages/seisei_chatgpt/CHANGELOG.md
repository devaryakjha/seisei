## 0.3.0-dev.0

- First release. `ChatGptAccount` signs a person in with ChatGPT (OAuth
  with PKCE, a loopback callback and dynamic client registration, as
  OpenAI documents for open-source and locally run apps), keeps the tokens
  fresh, lists the models their plan offers and builds an
  `OpenAiResponsesProvider` that bills their plan.
