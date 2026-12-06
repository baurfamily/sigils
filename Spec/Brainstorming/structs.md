# Records and Structs

We've implementing simple hashtable / dictionary style key/value collections. This document is about where to go next.

## Guiding thoughts
* a record is a unnamed/simple collection of key/value paris
* a struct is a named contract of the shape of a record (which can have required and optional keys)
* a struct can contain methods
* a record which meets the contract of a struct may be interpreted / coerced to that type in order to have methods executed against it
* an instance of a struct carries it's type with it, but it can be coerced into any other struct type that it matches the minimal contract (ie: required fields) for in order for method application

### maybe? (please forgive typos)

This is obviously not a literal example, but it might help us understand the OOP model and play around with syntax ideas.

```
{#Dog<#(\sound~"Bark") }
{#Cat<#(\sound~"Meow") }
{#Car<#(\make:string, \model:string) }

{#Mammal<#(
  \sound:string
  \legs:integer~4
  \paws:integer~.null
  )
    paws -> paws~legs
  ;
  {+:<#(name:string)
    "My name is {{name}}" ->sound
  }
  {+:<#(mute:boolean)
      // can only enter this factory if condition is met
      //factory-missing if no other factory matches shape and conditionals in the seed
      ?[mute == .true]
    ;
    "<waves>" ->sound
  }

  {:speak sound !print}
}


Dog#() ->spot
Cat#() ->whiskers
Car#(make: "Jeep", model: "Wrangler") ->jlu

spot !speak                   // prints "Bark"
whiskers !speak               // prints "Meow"
#(sound: "Hey there") !speak  // prints "Hey there"
#(mute: .true) !Mammal !speak // prints "<waves>"

// this is a type-error or coercion-error
jlu !speak
```

## defining structs
* a struct can have a factory (static method: `+`, exported: `:`, but no name required)
* a struct can have seed prefix - from declaration up to `;` - used for non-trivial init
* seed is for init that can happen on any struct creation
* factory is for taking some set of parameters and constructing a valid struct
* can have more than one factory, each is differentiated by either the shape of the required parameters (typically the struct) or the conditionals in the factory seed (new concept, might be the wrong syntax). I could see the `<1` or `<2` might be differentiable by looking at how many stack values precede and *can* be consumed: `| 1 2 !Type` would prefer `<2` but fallback to a matching `<1` if need be.
* In keeping with the philosophy of using the stack to consume "primary" parameters into a function, the language must decide by looking at the top of the stack to decide which function to call (we'll talk about collisions and lookup in a bit)
