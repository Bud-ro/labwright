with Interfaces;

package Lw with
  Pure
is

   type U8 is new Interfaces.Unsigned_8;
   type U16 is new Interfaces.Unsigned_16;
   type U32 is new Interfaces.Unsigned_32;
   type U64 is new Interfaces.Unsigned_64;
   type I32 is new Interfaces.Integer_32;

   type Big is range -(2 ** 62) .. 2 ** 62;

   U8_Modulus : constant := 2 ** 8;
   U16_Modulus : constant := 2 ** 16;
   U32_Last : constant := 2 ** 32 - 1;

   subtype Length is Big range 0 .. U32_Last;
   subtype Index is Big range 0 .. U32_Last - 1;

   None : constant U32 := U32'Last;

   type Byte_Array is array (Index range <>) of U8;

   subtype Bytes is Byte_Array with
     Predicate => Bytes'First = 0;

   type U32_Array is array (Index range <>) of U32;

   subtype Words is U32_Array with
     Predicate => Words'First = 0;

   type U64_Array is array (Index range <>) of U64;

   subtype Keys is U64_Array with
     Predicate => Keys'First = 0;

   function Fits (Room : Big; At_Offset : Big; Count : Big) return Boolean is
     (At_Offset >= 0 and then Count >= 0 and then Count <= Room and then At_Offset <= Room - Count);

end Lw;
