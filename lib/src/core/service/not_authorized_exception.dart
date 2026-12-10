/// The authenticated DID is not allowed to perform the operation, typically
/// because a record it refers to belongs to another DID. Routes map it to 403.
class NotAuthorizedException implements Exception {}
