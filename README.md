# Affinidi Meeting Place - Control Plane API for Dart

![Affinidi Meeting Place](./static/meetingplace-banner.png)

Affinidi Meeting Place - Control Plane API provides capabilities to enable the discovery of other participants to establish a connection and communicate securely. The Control Plane API enables participants to publish a connection offer that allows them to be discoverable and facilitates the creation of a secure communication channel with other participants.

The Control Plane API is built on Dart for a high-performance server, which provides optimal speed and stability for handling API requests.

> DISCLAIMER: Affinidi provides this API as a developer tool to facilitate decentralized discovery and messaging. Any personal data exchanged or stored via this tool is entirely initiated and controlled by end-users. Affinidi does not collect, access, or process such data. Implementing parties are responsible for ensuring that their applications comply with applicable privacy laws and user transparency obligations.

## Tables of Contents

- [Affinidi Meeting Place - Control Plane API for Dart](#affinidi-meeting-place---control-plane-api-for-dart)
  - [Tables of Contents](#tables-of-contents)
  - [Key Features](#key-features)
  - [Core Concepts](#core-concepts)
  - [Requirements](#requirements)
  - [Setting Up API Server](#setting-up-api-server)
    - [Environment Variables](#environment-variables)
    - [Local Setup using SSI Persistent Wallet](#local-setup-using-ssi-persistent-wallet)
      - [Run API in Development Mode](#run-api-in-development-mode)
      - [Update an Existing DID Document](#update-an-existing-did-document)
    - [Run Control Plane API using Docker](#run-control-plane-api-using-docker)
  - [Test API Server](#test-api-server)
  - [Working with Control Plane API](#working-with-control-plane-api)
    - [Authentication](#authentication)
    - [Calling Authenticated Endpoint](#calling-authenticated-endpoint)
    - [API References](#api-references)
    - [Matrix Authentication](#matrix-authentication)
  - [Secret Manager](#secret-manager)
    - [Secrets List](#secrets-list)
    - [Local Secret Manager](#local-secret-manager)
    - [AWS Secret Manager](#aws-secret-manager)
  - [Push Notifications](#push-notifications)
    - [AWS SNS Configuration](#aws-sns-configuration)
  - [Support \& Feedback](#support--feedback)
    - [Reporting technical issues](#reporting-technical-issues)
  - [Contributing](#contributing)

## Key Features

- **Discovery**: Enables the discovery of other participants within the Meeting Place through published invitations, enhancing digital interactions.

- **DID Authentication**: Uses DID and DIDComm Message for secure authentication to generate an access token to call endpoints.

- **Out-of-Band Invitation**: Enable out-of-band communication to establish a connection between participants (e.g., individuals, businesses, and AI agents).

- **Device Registration and Notification:** Secure device registration ensures seamless delivery of notifications on key events, including push notifications on the user's device.

- **Group Chat**: Provides group chat functionality, including management of members and sending notifications to group members.

- **Matrix Authentication**: Acts as the sole trusted issuer of short-lived JWTs that authorise participants to authenticate directly with a Matrix homeserver. Tokens are cryptographically bound to the caller's DID and the target homeserver using a deterministic derivation, keeping Matrix credentials fully managed server-side.


## Core Concepts

- **Decentralised Identifier (DID)** - A globally unique identifier that enables secure interactions. The DID is the cornerstone of Self-Sovereign Identity (SSI), a concept that aims to put individuals or entities in control of their digital identities.

- **Out-Of-Band** - The protocol defined in DIDComm enables sharing a DIDComm message or invitation through a transport method other than a direct, established DIDComm channel, such as via a QR code or a URL to create a new connection.

- **Discovery** - The Control Plane API allows participants to create connection offers or invitations that other parties can claim to initiate connection requests and establish a secure communication channel.

- **Matrix Homeserver** - A server that stores and routes messages via the Matrix protocol. The Control Plane acts as the sole trusted JWT issuer for Matrix login; clients authenticate through the challenge-response flow without touching Matrix credentials directly.

## Requirements

- Install Dart SDK ^3.6.0
- Install Redis
- Install Docker

## Setting Up API Server

### Environment Variables

List of the environment variables required to run the Control Plane API server.

| Variable Name       | Description                                                                                                                                                                                                                                                                                                                                                |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ENV                 | Specifies the environment in which the server is running. By default, it is set to `DEV`.                                                                                                                                                                                                                                                                  |
| SERVER_PORT         | Specifies the port on which the server listens for incoming requests.                                                                                                                                                                                                                                                                                      |
| API_ENDPOINT        | Defines the API endpoint (e.g., http://localhost) to receive requests from the callers.                                                                                                                                                                                                                                                                    |
| CONTROL_PLANE_DID   | The DID used for authentication (e.g., did:web:yourdomain.com). The caller will resolve the CONTROL_PLANE_DID to fetch the public key information and encrypt the DIDComm message containing the auth challenge string. For testing or running the server locally, use the `did:local:8080` - replace the `8080` depending on your configured SERVER_PORT. |                                                                                        |
| DIDCOMM_AUTH_SECRET | Specifies path and filename containing the didcommauth secret (e.g., `secrets/didcommauth.json`)                                                                                                                                                                                                                                                           |
| HASH_SECRET         | A secret value to enhance the security of hashing operations within the application.                                                                                                                                                                                                                                                                       |
| DID_DOCUMENT        | Specifies path and filename of the DID document parameter (e.g., `params/did_document.json`.                                                                                                                                                                                                                                                               |
| MATRIX_TOKEN_EXPIRY_IN_MINUTES | (Optional) Sets the JWT `exp` claim duration in minutes for Matrix login tokens issued by the `/v1/matrix/token` endpoint. Default: `5`.                                                                                                                                                                                          |

Configure the following environment variables if AWS is the selected option.

| Variable Name     | Description                                                                                                                                                                                                                                                                                                                             |
| ----------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AWS_REGION        | Specifies the AWS region to access the AWS services.                                                                                                                                                                                                                                                                                    |
| AWS_PROFILE       | (Optional) Specifies the AWS CLI profile name to use for credentials. When set, the server will use `aws configure export-credentials` to fetch credentials from the specified profile. This supports SSO, assumed roles, and standard profiles. If not set, falls back to `AWS_ACCESS_KEY`, `AWS_SECRET_KEY`, and `AWS_SESSION_TOKEN`. |
| AWS_ACCESS_KEY    | Specifies the AWS access key used when accessing AWS services. Only required if `AWS_PROFILE` is not set.                                                                                                                                                                                                                               |
| AWS_SECRET_KEY    | Specifies the AWS secret key used when accessing AWS services. Only required if `AWS_PROFILE` is not set.                                                                                                                                                                                                                               |
| AWS_SESSION_TOKEN | Specifies the AWS session token used when accessing AWS services with temporary credentials. Only required if `AWS_PROFILE` is not set.                                                                                                                                                                                                 |
|                   |

#### Storage Environment Variables

Configure the following environment variables if `ValKey` storage is the selected option.
                                                                             
| Variable Name     | Description                                                                                                                                                                                                                                                                                                                             |
| ----------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| STORAGE_ENDPOINT    | Specifies the endpoint for the storage instance to access the stored data. Use `localhost` when running the instance locally.                                                                                                                                                                                                                              |
| STORAGE_PORT        | Specifies the port used by the storage instance to handle requests. For example, if you use the default Redis configuration, the port will be `6379`.            
|                   |

If DynamoDB is chosen as the storage solution, configure the following environment variables in addition to the AWS-specific variables mentioned above.
                                                                             
| Variable Name     | Description                                                                                                                                                                                                                                                                                                                             |
| ----------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| DDB_TABLE_NAME    | Specifies the DynamoDB table name. |
|                   |

#### Push Notification Provider Environment Variables

If AWS SNS is used for push notification integration, configure the following environment variables along with the AWS-specific variables mentioned above.

                                                                             
| Variable Name     | Description                                                                                                                                                                                                                                                                                                                             |
| ----------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AWS_PLATFORM_APPLICATION_ARN    | Specifies the ARN of the AWS Platform Application configured to forward requests to push notification services such as Firebase. |
|                   |


### Local Setup using SSI Persistent Wallet

Run the Control Plane API server using the persistent wallet provided by [Affinidi SSI](https://pub.dev/packages/ssi) library.

> Execute the following commands inside the repository folder.

1. Create a copy the required files.

   Create a copy of `config.yml` from examples folder to the root of the directory.

   ```bash
   docker-compose -f dev/docker-compose.dev.yml up -d
   ```

2. Copy the application configuration file.

   ```bash
   cp examples/config/config.example.yml config.yml
   ```

3. Create a .env file to setup your environment.

   ```bash
   cp examples/env/.env.example .env
   ```

4. Create key pairs to generate JSON Web Keys (JWKs) for DIDCommAuth.

   ```bash
   mkdir -p ./keys ./params ./secrets

   openssl ecparam -name secp256k1 -genkey -noout -out ./keys/secp256k1.pem
   openssl ecparam -name prime256v1 -genkey -noout -out ./keys/p256.pem

   openssl genpkey -algorithm Ed25519 -out ./keys/ed25519.pem
   openssl pkey -in keys/ed25519.pem -pubout -out ./keys/ed25519-pub.pem
   ```

5. Run the setup script to generate JWKs from the key pairs.

   ```bash
   dart run script/setup.dart
   ```

   The script will generate the required secrets files to run the API server.

   For more info about managing secrets, go to the [Secrets List](#secrets-list) section.

   If you ran the setup script before, see [Update an Existing DID Document](#update-an-existing-did-document).

6. After setting up the required keys and secrets, run the server.

   ```bash
   dart run bin/server_local.dart -e dart
   ```

Navigate to `http://localhost:3000` or whichever host and port you use in the configuration to verify if the Control Plane API is running.

**NOTE:** The persistent wallet will be empty after each restart as it uses an in-memory storage solution.

#### Run API in Development Mode

Use [nodemon](https://www.npmjs.com/package/nodemon) to apply the code changes directly while running the API server. Use the following command to install it globally on your machine.

```bash
npm install -g nodemon
```

After installing `nodemon`, run the API server using the following command.

```bash
nodemon -x "dart run bin/server_local.dart " -e dart
```

The repository provides different server_*.dart files. Depending on the implementation, Dart files ensure you run the correct server file.

#### Update an Existing DID Document

DID documents generated by the setup script in v1.0.0 and earlier list the Ed25519 key (`<CONTROL_PLANE_DID>#3`) under `keyAgreement`. Ed25519 is signing-only, so DIDComm clients fail to match key agreement curves against it. Fix `params/did_document.json` with:

```bash
dart run script/setup.dart --update-key-agreement
```

This only rewrites `keyAgreement` and keeps all keys and secrets. Do not run the setup script without the flag to fix this: it generates a new Ed25519 signing key, which invalidates every token already issued, and a new hash secret (`secrets/hash_secret.json`), so stored offers and device mappings no longer match their hashed IDs.

On AWS, the server reads the DID document from the SSM parameter named in `DID_DOCUMENT` and caches it after the first read. Update that parameter with the new `params/did_document.json` content and restart the service.


### Run Control Plane API using Docker

To run the Control Plane API with Docker, follow these steps:

1. Create a copy the required files.
   Copy the example Docker Compose file to a new docker-compose.yml file:

   ```bash
   cp examples/docker/local/docker-compose.example.yml docker-compose.yml
   ```

   Create a copy of `config.yml` from examples folder to the root of the directory.

   ```bash
   cp examples/config/config.example.yml config.yml
   ``` 

2. Set environment variables in the docker file.

   - Open the newly copied docker-compose.yml file and update the necessary environment variables, such as storage, API endpoint, and [secrets](#secrets-list).
   - For more information about environment variables, refer to [environment variables section](#environment-variables).

3. Create key pairs to generate JSON Web Keys (JWKs) for DIDCommAuth.

   ```bash
   mkdir -p ./keys ./params ./secrets

   openssl ecparam -name secp256k1 -genkey -noout -out ./keys/secp256k1.pem
   openssl ecparam -name prime256v1 -genkey -noout -out ./keys/p256.pem

   openssl genpkey -algorithm Ed25519 -out ./keys/ed25519.pem
   openssl pkey -in keys/ed25519.pem -pubout -out ./keys/ed25519-pub.pem
   ```

4. Run the setup script to generate JWKs from the key pairs.

   ```bash
   dart run script/setup.dart
   ```

   The script will generate the required secrets files to run the API server.

   For more info about managing secrets, go to the [Secrets List](#secrets-list) section.

   If you ran the setup script before, see [Update an Existing DID Document](#update-an-existing-did-document).

5. Start the application using docker compose build command:
   
   ```bash
   docker-compose up --build
   ```

Navigate to `http://localhost:3000` or whichever host and port you use in the configuration to verify if the Control Plane API is running.


For more examples using different environment configurations, refer to the [Docker examples](https://github.com/affinidi/affinidi-meetingplace-controlplane-api-dart/blob/main/examples/docker/) folder for additional setup variations and use cases.

## Test API Server

1. Ensure that the `.env` file is set up and properly configured.

2. Install dependencies and prepare code.

   ```bash
   dart pub get
   dart run build_runner build
   ```

3. Generate the keys when necessary. Skip if you have done this step, but see [Update an Existing DID Document](#update-an-existing-did-document).

   ```bash
   dart run script/setup.dart
   ```

4. Run the server if it is not yet running.

   ```bash
   dart run bin/server_local.dart
   ```

5. While the server is running, run the test script.

   ```bash
   dart test --chain-stack-traces
   ```

## Working with Control Plane API

The Control Plane API requires an access token to call the endpoints. It uses a Decentralised Identifier (DID) and a DIDComm Message to authenticate users and generate the required token.

### Authentication

The Control Plane API expects the Bearer Token to be present in the Authorization header of the request header. To obtain the token, a 2-step API request is required.

1. Make a POST `/authenticate/challenge` with your DID as the payload. 

   ```bash
   POST /v1/authenticate/challenge

   {
      "did": "did:peer:...."
   }
   ```

   The endpoint returns a challenge string response required in the subsequent request as part of a DIDComm message using the `challengeToken` property and your DID.

   ```json
   {
      "challenge": "string"
   }
   ```

   Sign the DIDComm message with the private key associated with your DID and encrypt it with the Control Plane API's public key published through its DID, proving ownership of the DID used on Step 1.

2. After building the DIDComm message with a challenge string and encoding it with base64, call the `/authenticate` endpoint to obtain the token.

   ```bash
   POST /v1/authenticate

   {
      "challenge_response": "string"
   }
   ```

   The endpoint will return the access token and its expiry. `refresh_token` and `refresh_expires_at` are deprecated: there is no refresh endpoint, and refresh tokens are not accepted as bearer tokens (refresh tokens issued before this change still are, until they expire, so an upgrade doesn't log users out). Authenticate again once the access token expires. The fields will be removed once the client SDKs no longer require them.

   ```json
   {
      "access_token": "string",
      "access_expires_at": "string",
      "refresh_token": "string",
      "refresh_expires_at": "string"
   }
   ```

Use the access token in the Authorization header to call protected endpoints, such as device registration and publishing connection offers for discovery.

Refer to the [authentication flow](https://github.com/affinidi/affinidi-meetingplace-controlplane-api-dart/blob/main/docs/authentication.md) document for more details.

### Calling Authenticated Endpoint

To call the authenticated API endpoints, use the `DIDCommAuthToken` generated from the `/authenticate` using DID and DIDComm Message.

**Endpoint:** POST `/v1/check-offer-phrase`
**Header:** Auhorization: Bearer <DidCommTokenAuth>

**Request** `application/json` 

```bash
{
  "offerPhrase": "ExistingOfferPhrase"
}
```

**Response** `application/json`

```json
{
  "isInUse": true
}
```

### API References

Refer to the [list of available](https://github.com/affinidi/affinidi-meetingplace-controlplane-api-dart/blob/main/docs/api_references/) endpoints from the Control Plane API.

### Matrix Authentication

The Control Plane API issues short-lived JWTs that clients use to authenticate with a Matrix homeserver via the `org.matrix.login.jwt` login type. The flow uses the same challenge-response pattern as DIDComm authentication, but the token returned is a Matrix login token, not a Control Plane access token.

1. Request a Matrix challenge by posting the caller's DID.

   ```bash
   POST /v1/matrix/challenge

   {
     "did": "did:peer:..."
   }
   ```

   The endpoint returns a challenge valid for 1 minute, bound to the `matrix_token` purpose. It may only be consumed at `/v1/matrix/token`.

   ```json
   {
     "challenge": "string"
   }
   ```

2. Sign the DIDComm message with the challenge and post it along with the target homeserver URL.

   ```bash
   POST /v1/matrix/token

   {
     "challenge_response": "string",
     "homeserver": "https://matrix.yourdomain.com"
   }
   ```

   The endpoint returns a short-lived JWT signed with the Control Plane's `didcommauth` key.

   ```json
   {
     "token": "string"
   }
   ```

Pass this token to the Matrix homeserver's `/_matrix/client/v3/login` endpoint using the `org.matrix.login.jwt` login type. The homeserver must be configured to trust JWTs issued by this Control Plane (see the homeserver [`jwt_secret` configuration](https://element-hq.github.io/synapse/latest/jwt.html)).

The Matrix user ID is derived deterministically: `localpart = sha256(did + "|" + hostname)`, where `hostname` is the host component of the homeserver URL (no scheme, no port). This derivation is consistent across the Control Plane and the SDK; callers must never compute or pass Matrix user IDs directly.

## Secret Manager

The Control Plane API currently supports two secret managers.

- [Local Secret Manager](#local-secret-manager)
- [AWS Secret Manager](#aws-secret-manager)

To define which secret manager to use, set the `SECRET_MANAGER` variable in the environment configuration file.

If you wish to extend the list of supported secret managers or modify the existing implementation's functionality, refer to the [`secret_manager.dart`](https://github.com/affinidi/affinidi-meetingplace-controlplane-api-dart/blob/main/lib/src/packages/secret_manager/secret_manager.dart) file. 

### Secrets List

To generate secrets automatically, run `dart run script/setup.dart`.

| Secret Name   | Description                                                                                                                                                                                                          |
| ------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `didcommauth` | To sign and verify tokens, generate and configure the `didcommauth` secret. This secret is stored differently depending on the secret manager in use. The secret is a JSON string containing a list of private JWKs. |
| `hash_secret` | A secret value used to enhance the security of hashing operations within the application.                                                                                                                            |

### Local Secret Manager

If you're using a local secret manager, specify the path to the JSON file containing the secret value using the `DIDCOMM_AUTH_SECRET` environment variable. For example:

```bash
DIDCOMM_AUTH_SECRET=secrets/didcommauth.json
HASH_SECRET=secrets/hash-secret.txt
```

### AWS Secret Manager

If you're using AWS Secrets Manager, the `DIDCOMM_AUTH_SECRET` environment variable must contain the secret's name stored in AWS Secrets Manager, rather than the file path.

```bash
DIDCOMM_AUTH_SECRET=<MY_AWS_SECRET_NAME>
```

## Push Notifications

### AWS SNS Configuration

When using AWS SNS, correctly configure the necessary AWS credentials in your environment using one of these methods:

**Option 1: Using AWS Profile (Recommended)**
```bash
AWS_PROFILE=my-profile
AWS_REGION=us-east-1
```

**Option 2: Using Direct Credentials**
```bash
AWS_ACCESS_KEY_ID=AKIA...
AWS_SECRET_ACCESS_KEY=...
AWS_SESSION_TOKEN=...  # Optional, for temporary credentials
AWS_REGION=us-east-1
```

When `AWS_PROFILE` is set, the server will use the AWS CLI to fetch credentials from the specified profile. This method supports:
- Standard IAM user profiles
- SSO (IAM Identity Center) profiles
- Assumed role profiles
- Temporary credentials with automatic expiration handling

The AWS SNS provider requires specific IAM permissions to function correctly. Ensure that your IAM policies allow the following actions: 

- `sns:Publish` 
- `sns:CreatePlatformEndpoint`.

You can also set the `pushNotificationCustomKeyProperty` property in your configuration to match the client's setup when receiving a push notification. This property specifies the key within the push notification that contains custom metadata.

```yml
deviceNotification:
  pushNotificationCustomKeyProperty: "affinidiInfo"
```

## Support & Feedback

If you face any issues or have suggestions, please don't hesitate to contact us using [this link](https://share.hsforms.com/1i-4HKZRXSsmENzXtPdIG4g8oa2v).

### Reporting technical issues

If you have a technical issue with the project's codebase, you can also create an issue directly in GitHub.

1. Ensure the bug was not already reported by searching on GitHub under
   [Issues](https://github.com/affinidi/affinidi-meetingplace-controlplane-api-dart/issues).

2. If you're unable to find an open issue addressing the problem,
   [open a new one](https://github.com/affinidi/affinidi-meetingplace-controlplane-api-dart/issues/new).
   Be sure to include a **title and a clear description**, as much relevant information as possible,
   and a **code sample** or an **executable test case** demonstrating the expected behaviour that is not occurring.


## Contributing

Want to contribute?

Head over to our [CONTRIBUTING](https://github.com/affinidi/affinidi-meetingplace-controlplane-api-dart/blob/main/CONTRIBUTING.md) guidelines.
