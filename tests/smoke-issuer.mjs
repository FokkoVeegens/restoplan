import { generateKeyPairSync, randomUUID, sign } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { createServer } from "node:https";

const [certPath, keyPath, identitiesPath] = process.argv.slice(2);
const { AzureAd__Instance, AzureAd__TenantId, AzureAd__ClientId } = process.env;
if (!certPath || !keyPath || !identitiesPath || !AzureAd__Instance || !AzureAd__TenantId || !AzureAd__ClientId) {
  throw new Error("The smoke issuer requires TLS files, an identities output path, and the CI AzureAd settings.");
}

const instance = new URL(AzureAd__Instance);
if (instance.protocol !== "https:" || instance.hostname !== "127.0.0.1" || !instance.port) {
  throw new Error("The smoke issuer must use HTTPS on a loopback port.");
}
const issuer = new URL(`${AzureAd__TenantId}/v2.0`, instance).href;
const jwksUrl = new URL("/jwks", instance).href;
const { publicKey, privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const kid = randomUUID();
const jwks = { keys: [{ ...publicKey.export({ format: "jwk" }), kid, use: "sig", alg: "RS256", issuer }] };

function createIdentity() {
  const oid = randomUUID();
  const now = Math.floor(Date.now() / 1000);
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const claims = {
    iss: issuer, aud: AzureAd__ClientId, tid: AzureAd__TenantId,
    sub: oid, oid, scp: "access_as_user", ver: "2.0",
    iat: now, nbf: now, exp: now + 600,
  };
  const payload = `${encode({ alg: "RS256", typ: "JWT", kid })}.${encode(claims)}`;
  const signature = sign("RSA-SHA256", Buffer.from(payload), privateKey).toString("base64url");
  return { oid, token: `${payload}.${signature}` };
}

createServer({ cert: readFileSync(certPath), key: readFileSync(keyPath) }, (request, response) => {
  const metadataPath = `${new URL(issuer).pathname}/.well-known/openid-configuration`;
  if (request.method !== "GET" || (request.url !== metadataPath && request.url !== "/jwks")) {
    response.writeHead(404).end();
    return;
  }
  response.writeHead(200, { "Content-Type": "application/json" });
  response.end(JSON.stringify(request.url === "/jwks" ? jwks : { issuer, jwks_uri: jwksUrl }));
}).listen(Number(instance.port), instance.hostname, () => {
  writeFileSync(identitiesPath, JSON.stringify([createIdentity(), createIdentity()]), { mode: 0o600, flag: "wx" });
});
