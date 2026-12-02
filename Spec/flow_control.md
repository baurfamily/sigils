# Flow Control

## but first, comparisons

Booleans should be supported directly.

Comparisons are set off by brackets, but no need to reinvent the wheel:

```sigils
[ 10 > 20 ] ->isFalse
[ 10 <= 20 ] ->isTrue
[ isFalse == isTrue ] ->isAlsoFalse
```

However, since we're stack based, we can *also* do:

```sigils
10 20 > ->isFalse
10 20 <= -> isTrue
isFalse isTrue == ->isAlsoFalse
```

Essentially, the brackets keep the operands off the stack, only the result is pushed onto it.

Sidenote: maybe this is a way to allow infix mathematical operations: `[ 10 + 20 ]`. Will need to think more about this, and if the brackets work for each operation individually or if they can surround an entire complex expression.

Also, logical operators:

```sigils
[ true && false ] ->isFalse
[ true || false ] ->isTrue
```

Response to part of my own side note: Probably we'll require brackets around everything for now, to make parsing and order of operations clear. If we want to simplify, we can come up with operation precidence at some point in the future. That would mean a more complex example might be:

```sigils
[[ [ 3 * 3 ] / [ 1 + 2] ] == 3 ] ->isTrue
```

Obviously, this is verbose. We'll just deal with it for now.

## Flow control

### if-statements

(This is a bit of repeat of the original brainstorming doc, but with more examples to play with the syntax.)

Let's pretend we can read user input.

```sigils
"Continue?" !prompt ->response
(? l[ response == "Y" ], !continue, !stop )
```

Or:

```sigils
"Continue?" !prompt ->response
[ continue == "Y" ] ->shouldContinue
(? shouldContinue, !continue, !stop )
```

Of course, the 2nd and 3rd items in the tuple can be anonymous function definitions as well, making this look marginally more like a traditional flow control statement. Combining that with an in-line stack (see the collection_ideas.md) and a post-fix conditional:

```sigils
(?
  |"Continue" !prompt "Y" ==|,
  {
    true
    statements
  }, {
    false
    statements
  }
)
```

### switch-statmeents

All of the above examples for if-statements I'm pretty certain of (other than the exact position/attachment of the `?` and if the parens are the right enclosing symbols).

I'm less sure of how to support a switch-style syntax (or maybe a table dispatch syntax). Some ideas:

```sigils
10
20
?(<2
  ( [ @0 > @1 ], "greater" )
  ( [ @0 < @1 ], "less" )
  ( [ @0 == @1 ], "equal" )
  ( "shouldn't get here" )
)>1
```

*result:* `greater`

What's going on here? The lead-in to the dispatch tuple reads in two values from the stack. Then, each conditional tuple is given a copy of that stack to reference. Each matching tuple is evaluated and potentially executed. A 1-tuple is treated like a default (ie: no conditinal therefore it always run). I think it's reasonable to have a false-path as well for this sort of dispatch, although I'm not sure how often that style would be used (maybe for debugging, or some other side-effect).
