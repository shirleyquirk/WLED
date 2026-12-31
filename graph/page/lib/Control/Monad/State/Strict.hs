-- | The part of `mtl` that patches use, for MicroHs, which doesn't come with it.
module Control.Monad.State.Strict
  ( StateT (..), State, get, put, modify, gets, state, lift, evalStateT, execStateT, runState
  , module Control.Monad
  ) where

import Control.Monad
import Data.Functor.Identity

newtype StateT s m a = StateT { runStateT :: s -> m (a, s) }

type State s = StateT s Identity

instance Monad m => Functor (StateT s m) where fmap = liftM
instance Monad m => Applicative (StateT s m) where { pure a = StateT (\s -> pure (a, s)); (<*>) = ap }
instance Monad m => Monad (StateT s m) where
  m >>= f = StateT (\s -> runStateT m s >>= \r -> case r of (a, s') -> runStateT (f a) s')

state :: Monad m => (s -> (a, s)) -> StateT s m a
state f = StateT (pure . f)

get :: Monad m => StateT s m s
get = state (\s -> (s, s))

gets :: Monad m => (s -> a) -> StateT s m a
gets f = state (\s -> (f s, s))

put :: Monad m => s -> StateT s m ()
put s = state (const ((), s))

modify :: Monad m => (s -> s) -> StateT s m ()
modify f = state (\s -> ((), f s))

lift :: Monad m => m a -> StateT s m a
lift m = StateT (\s -> m >>= \a -> pure (a, s))

evalStateT :: Monad m => StateT s m a -> s -> m a
evalStateT m s = fst <$> runStateT m s

execStateT :: Monad m => StateT s m a -> s -> m s
execStateT m s = snd <$> runStateT m s

runState :: State s a -> s -> (a, s)
runState m = runIdentity . runStateT m
