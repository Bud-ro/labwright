with Lw.Types;      use Lw.Types;
with Lw.Table_Rows; use Lw.Table_Rows;

package Lw.Wire_Types with
  Pure,
  Always_Terminates
is

   type Reading is record
      Type_Of  : U32;
      Disagree : Boolean;
   end record;

   function Wire_Type
     (Pool    : Byte_Array;
      Types   : Type_Array;
      Pools   : Pool_Array;
      Words   : Word_Array;
      Texts   : Text_Array;
      Objects : Object_Row_Array;
      W       : Wire_Row;
      Ends    : Wire_End_Row_Array) return Reading
   with
     Pre => Pool'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Objects'First = 0;

   function End_Type
     (Pool    : Byte_Array;
      Types   : Type_Array;
      Pools   : Pool_Array;
      Words   : Word_Array;
      Texts   : Text_Array;
      Objects : Object_Row_Array;
      W       : Wire_Row;
      E       : Wire_End_Row) return U32
   with
     Pre => Pool'First = 0 and then Types'First = 0 and then Pools'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Objects'First = 0;

end Lw.Wire_Types;
