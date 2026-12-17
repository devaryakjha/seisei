## Unreleased

- When the code exchange right after a new registration returns
  `invalid_grant`, authorize once more with the issued client id, as
  OpenAI's guide says.
- Save the client id OpenAI issues as soon as the callback brings it, so a
  sign-in that fails at the token exchange does not register the same host
  again on the next try.
- New `ChatGptAuthErrorCode.rejected` for requests OpenAI refuses; `denied`
  now means only that the person declined. Messages carry OpenAI's error
  and description.

## 0.3.0-dev.0

- First release. `ChatGptAccount` signs a person in with ChatGPT (OAuth
  with PKCE, a loopback callback and dynamic client registration, as
  OpenAI documents for open-source and locally run apps), keeps the tokens
  fresh, lists the models their plan offers and builds an
  `OpenAiResponsesProvider` that bills their plan.
