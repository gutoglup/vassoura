import Dispatch

/// Runs tasks that block their thread, such as disk reads and waiting for a
/// process, on a Dispatch queue. Swift's own threads are about one per core
/// and do not grow, so blocking them holds back other tasks of that priority.
///
/// Cancellation works as on any task. Callers bound how much they
/// run at once: a blocked queue gets more threads.
public final class BlockingExecutor: TaskExecutor {
  public static let shared = BlockingExecutor()

  private let queue = DispatchQueue(label: "vassoura.blocking", attributes: .concurrent)

  public func enqueue(_ job: consuming ExecutorJob) {
    // Dispatch passes on the quality of service of the thread that asks.
    let job = UnownedJob(job)
    queue.async {
      job.runSynchronously(on: self.asUnownedTaskExecutor())
    }
  }
}
