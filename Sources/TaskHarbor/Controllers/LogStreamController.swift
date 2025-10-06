import Vapor

struct LogStreamController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let logs = routes.grouped("api", "v1", "builds")
        logs.get(":id", "logs", "stream", use: stream)
    }

    // Server-Sent Events: text/event-stream
    func stream(_ req: Request) async throws -> Response {
        guard let id = req.parameters.get("id", as: UUID.self) else {
            throw Abort(.badRequest)
        }
        let (subId, asyncStream) = await req.application.logBroadcaster.subscribe(buildID: id)

        var headers = HTTPHeaders()
        headers.replaceOrAdd(name: .contentType, value: "text/event-stream; charset=utf-8")
        headers.replaceOrAdd(name: .cacheControl, value: "no-cache")
        headers.replaceOrAdd(name: .connection, value: "keep-alive")

        let allocator = req.application.allocator

        let body = Response.Body.init(stream: { writer in
            Task.detached {
                do {
                    for await chunk in asyncStream {
                        if chunk.isEmpty { continue }
                        let normalized = chunk.replacingOccurrences(of: "\r\n", with: "\n")
                        let ssePayload = normalized
                            .split(separator: "\n", omittingEmptySubsequences: false)
                            .map { "data: \($0)" }
                            .joined(separator: "\n") + "\n\n"
                        var buffer = allocator.buffer(string: ssePayload)
                        _ = try? await writer.write(.buffer(buffer)).get()
                    }
                    await req.application.logBroadcaster.unsubscribe(buildID: id, id: subId)
                    _ = try? await writer.write(.end).get()
                } catch {
                    var buffer = allocator.buffer(string: "data: [stream-error] \(error)\n\n")
                    _ = try? await writer.write(.buffer(buffer)).get()
                    _ = try? await writer.write(.end).get()
                }
            }
        })

        return Response(status: .ok, headers: headers, body: body)
    }
}
