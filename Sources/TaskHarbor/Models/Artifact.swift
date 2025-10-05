import Vapor
import Fluent
import TaskHarborCore

final class Artifact: Model, Content, @unchecked Sendable{
    static let schema = "artifacts"

    @ID(key: .id)
    var id: UUID?

    @Parent(key: "build_id")
    var build: Build

    @Field(key: "name")
    var name: String

    @Field(key: "path")
    var path: String

    @Field(key: "content_type")
    var contentType: String?

    @Field(key: "size")
    var size: Int?

    init() {}

    init(id: UUID? = nil, buildID: UUID, name: String, path: String, contentType: String?, size: Int?) {
        self.id = id
        self.$build.id = buildID
        self.name = name
        self.path = path
        self.contentType = contentType
        self.size = size
    }
}
