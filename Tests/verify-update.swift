import Foundation
import CryptoKit
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: CommandLine.arguments[1])!)
let signature = Data(base64Encoded: CommandLine.arguments[2])!
let archive = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
guard key.isValidSignature(signature, for: archive) else { fatalError("Assinatura do pacote inválida") }
var tampered = archive
tampered.append(0)
guard !key.isValidSignature(signature, for: tampered) else { fatalError("Pacote alterado aceito") }
print("PASS: a chave pública aceita o conteúdo assinado e rejeita uma cópia alterada")
