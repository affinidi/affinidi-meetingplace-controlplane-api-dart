# DidAuthenticateOK
## Parameters

| Name | Type | Description | Notes |
|------------ | ------------- | ------------- | -------------|
| **access\_token** | **String** |  |   |
| **access\_expires\_at** | **String** | date and time the access token expires in ISO-8601 format, e.g. 2023-09-20T07:12:13 |   |
| **refresh\_token** | **String** | Deprecated; will be removed once the client SDKs no longer require it. Not accepted as a bearer token (except refresh tokens without a token type, issued before 22 Dec 2026 00:00 UTC, until they expire) and there is no refresh endpoint; authenticate again once the access token expires. | [deprecated] |
| **refresh\_expires\_at** | **String** | Deprecated; will be removed once the client SDKs no longer require it. Date and time the refresh token expires in ISO-8601 format, e.g. 2023-09-20T07:12:13 | [deprecated] |

