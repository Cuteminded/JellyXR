extends RefCounted

static func run(tree: SceneTree, work: Callable) -> Variant:
	var result := []
	var task := WorkerThreadPool.add_task(func(): result.append(work.call()))
	await tree.process_frame
	while not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	return result[0]
