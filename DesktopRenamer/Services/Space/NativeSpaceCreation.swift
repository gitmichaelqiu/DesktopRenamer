import AppKit
import ObjectiveC

/// Runtime adapter for SkyLight's synchronous desktop creation operation.
/// Call only on the main actor, where AppKit has registered the bridge delegate.
@MainActor
enum NativeSpaceCreation {
    enum Failure: Error {
        case unavailable
        case creationFailed
        case creationUnconfirmed
    }

    private typealias Initializer = @convention(c) (NSObject, Selector, UInt32, NSDictionary) -> Unmanaged<NSObject>?
    private typealias Perform = @convention(c) (NSObject, Selector) -> Unmanaged<NSObject>?
    private typealias SpaceIDGetter = @convention(c) (NSObject, Selector) -> UInt64

    static func create() throws -> UInt64 {
        let initialize = NSSelectorFromString("initWithOptions:values:")
        let perform = NSSelectorFromString("performWithWMBridgeDelegate")
        let readSpaceID = NSSelectorFromString("spaceID")

        guard let operationClass = NSClassFromString("SLSBridgedSpaceCreateOperation") as? NSObject.Type,
              let initializerMethod = class_getInstanceMethod(operationClass, initialize),
              method_getNumberOfArguments(initializerMethod) == 4,
              hasReturnType(initializerMethod, encoding: "@"),
              hasArgumentType(initializerMethod, index: 2, encoding: "I"),
              hasArgumentType(initializerMethod, index: 3, encoding: "@"),
              let performMethod = class_getInstanceMethod(operationClass, perform),
              method_getNumberOfArguments(performMethod) == 2,
              hasReturnType(performMethod, encoding: "@"),
              let resultClass = NSClassFromString("SLSBridgedWindowManagementOperationSpaceIDResult"),
              let getterMethod = class_getInstanceMethod(resultClass, readSpaceID),
              method_getNumberOfArguments(getterMethod) == 2,
              hasReturnType(getterMethod, encoding: "Q"),
              let allocated = operationClass.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject else {
            throw Failure.unavailable
        }

        let initializeOperation = unsafeBitCast(method_getImplementation(initializerMethod), to: Initializer.self)
        guard let operation = initializeOperation(allocated, initialize, 0, [:] as NSDictionary)?.takeRetainedValue() else {
            throw Failure.creationFailed
        }

        let performOperation = unsafeBitCast(method_getImplementation(performMethod), to: Perform.self)
        guard let result = performOperation(operation, perform)?.takeUnretainedValue(),
              result.isKind(of: resultClass) else {
            throw Failure.creationUnconfirmed
        }

        let getSpaceID = unsafeBitCast(method_getImplementation(getterMethod), to: SpaceIDGetter.self)
        let spaceID = getSpaceID(result, readSpaceID)
        guard spaceID != 0 else { throw Failure.creationUnconfirmed }
        return spaceID
    }

    private static func hasReturnType(_ method: Method, encoding: String) -> Bool {
        let type = method_copyReturnType(method)
        defer { free(type) }
        return String(cString: type) == encoding
    }

    private static func hasArgumentType(_ method: Method, index: UInt32, encoding: String) -> Bool {
        guard let type = method_copyArgumentType(method, index) else { return false }
        defer { free(type) }
        return String(cString: type) == encoding
    }
}
