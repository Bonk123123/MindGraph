package workerpool

import (
	"context"
	"sync"
)

type Runner interface{ Run(context.Context) }
type Pool struct {
	runner Runner
	size   int
}

func NewPool(runner Runner, size int) *Pool {
	if size <= 0 {
		panic("pool size must be positive")
	}
	return &Pool{runner: runner, size: size}
}

func (p *Pool) Run(ctx context.Context) {
	var wg sync.WaitGroup
	for i := 0; i < p.size; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			p.runner.Run(ctx)
		}()
	}
	wg.Wait()
}
