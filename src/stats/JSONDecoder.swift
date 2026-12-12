let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
let stats = try decoder.decode(QelthrixBottomStats.self, from: jsonData)
