with Interfaces;

package Lw with
  Pure
is

   type U8 is new Interfaces.Unsigned_8;
   type U16 is new Interfaces.Unsigned_16;
   type I16 is new Interfaces.Integer_16;
   type U32 is new Interfaces.Unsigned_32;
   type I32 is new Interfaces.Integer_32;
   type U64 is new Interfaces.Unsigned_64;
   type I64 is new Interfaces.Integer_64;
   type F64 is new Interfaces.IEEE_Float_64;

   Max_Offset : constant := 2 ** 62;

   subtype Offset is I64 range 0 .. Max_Offset;
   subtype Position is Offset range 0 .. Max_Offset - 1;

   None : constant := -1;

   subtype Optional_Offset is I64 range None .. Max_Offset;

   U8_Bits : constant := 8;
   U32_Last : constant := 2 ** 32 - 1;

   type Byte_Array is array (Position range <>) of U8;

   subtype Bytes is Byte_Array with
     Predicate => Bytes'First = 0;

   type U64_Array is array (Position range <>) of U64;

   subtype Words is U64_Array with
     Predicate => Words'First = 0;

end Lw;
