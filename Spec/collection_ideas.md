# More brainstorming

A small pre-amble. I think so far, I've leaned in too far to "everything is a stack" - but there will be some more of that here. Still, I think we may look at places in which the stack isn't used (for naming things, or for arguments potentially).

What isn't flexible is that I want all traditional *keywords* to be symbols to stay on theme with the language.

## arrays

Arrays, when you get down to it, are just a stack (and vice-versa).

We'll define '|` as a stack boundary. We'll refer to the stack of the main thread the main stack (or public stack?). The `|` creates a sort of separator that can be used to build a new stack for storage in a variable. This behavior is modified slightly by the sigil(s) that follow.

Some examples (newline white-space will be used for clarity):

```sigils
10
20
| 1 2 3 4 5 | ->my_array
30
```

This would leave the main program stack as `10 20 30` and a variable named `my_array` with `1 2 3 4 5`. The key here is that the "closing" pipe was followed by a stack read/store. If that hadn't be there, we would ...

```sigils
|
  10
  20
  |
    100
    200
    300
  | ->hundreds
  30
| ->tens
```

Note that this doesn't lead to nested arrays, although that could be accomplished with the `@` read syntax:

```sigils
|
  | 1 1 1 | ->@0
  | 2 2 2 | ->@0
  | 3 3 3 | ->@0
| ->array_of_arrays
```

*side note:* I wonder if we can/should use a shortened form of this to make nested arrays easier, something like `|>`. That kind of brings up the question as to if `<|` means something, or if it should.

### boundary w/out storage

Imagine a stack with a number of pipes:

```sigils
| 1 2 3 | 10 20 30 | 100 200 300
```

Note: none of those are "closed" (since there is no storage sigil). Later we'll talk about loops, but for now, let's just assume we have a method called `!average` which will consume items from the stack. The pipe serves as a boundary which will stop the looe.

From the previous stack:

```sigils
!average
```

*prints:* `200`
*stack now has:* `| 1 2 3 | 10 20 30`

# tuples

```sigils
  (10, 20) # tuple of 10 and 20
  ('foo', 'bar') # a tuple of foo and bar
```

Tuples do *not* go through the stack first. For example, the `|` goes on the stack as it's own symbol, and may be consumed later to construct an array, but here the `(` tells the parser to keep parsing and eventually put the whole tuple on the stack.
The results of the above will be a stack with two 2-tuplers on it.

Tuples can be n-sized, simply by adding more terms.

Also, it seems reasonable that we'll have a way to construct a tuple:

```sigils
10
20
!tuple
```

*result:* (10, 20)

# strucs (& classes?)

## but first, more on calls (methods/functions)

Note: I like the swift distinction that structs are always copied (or not, if immutable) and classes are passed by reference. I think it's a useful distinction to utilize, if we can make that distinction clear.

I've been toying with using `<<` to define a struct for passing into functions (I love named parameters in languages).

Consider that most methods/functions have a "primary" target of the call, but there may be other things that are requires to tweak the results. Take, for example, the `!tuple` function proposed above. It could be that we want to have more than 2 stack values consumed. Where would you put that value? If it's on the stack itself (as the "first" value - counting backwards) then it would be required in every call, but it seems reasonable to assume a default. We could also use the pipe as a stop, but then every tuple construction would require a pipe first (which may or may not be desireable). Instead, consider:

```sigils
10 20 30 40 !tuple<<n: 3>>
```

This would leave the stack as:

```sigils
10
( 40, 30, 20 )  # probably this, or reversed?
```

The `<<name: value>>` is an in-line struct. They can contain multiple key/value pairs:

```sigils
"hello world" !print<<font: "Times", size:10, style:|'bold' 'italic'|>>
```

*Note:* I slipped in an in-line private stack/array in there as well. Maybe that should be a tuple instead. I think that depends on how logical it is for the parser to deal with in-line stacks like that vs. the tuple syntax. (I prefer the in-line stack, since conceptually tuples can be different, but they may be functionally interchangeable).

Philosophically, I think it makes some logical sense that the method will take the top stack value as it's type that its operating on (and consuming from the stack). The options passed in after the method call in the anonymous struct are *all* optional parameters.

## about the struct

In the (anonymous) usage above, the struct is functionally identical to a dictionary / hash table. As with tuples, this is essentially done in a single line on the stack, so doing stack operations in the middle won't work (maybe *that's* the distinction of the private stack, is allowing some code in-line to the key/value syntax?).

### method definition changes

```sigils
{:print<1 >(font, size, style)
  # method body
}
```

This hints that we might want to support naming incoming parameters as well: `{:print<(str) >(...)`

### construction

I love the object construction that happens in javascript, so I want to have structs be able to construct quickly with key/values if the keys match locally accessible variable names (not sure how much we can lean into this for arrays as well)

```sigils
"Times" ->font
10 ->size
|'bold' 'italic'| ->style

"hello world" !print<<font, size, style>>
```

Not sure how we would pass in a saved struct? `>>saved<<` ?

## named structs

This is where we get object oriented!

Instead of passing an anonymous struct, let's make an object that can do something similar:

```sigils
<<StyledString
  - wrapped_string # required (ie: no default)
  - font: "Monaco"
  - size: 10
  - style: || # (empty stack)

  {:print<1
    # do printing stuff
  }
>>
```

### Open questions

* coersions (from string to StyledString, for example above)
* public/private methods ( {:name } vs {name } maybe? matches variables binding syntax - is that good or bad?)
* static methods? static vars?
* types on vars?

How does the runtime know to call *this* print and not the system one? Maybe:

```sigils
"Hello" !StyledString:print
StyledString:"World" !print
```
