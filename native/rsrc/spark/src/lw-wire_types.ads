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
     (Pool    : Bytes;
      Types   : Type_Table;
      Pools   : Pool_Table;
      Words   : Word_Table;
      Texts   : Text_Table;
      Objects : Object_Row_Array;
      W       : Wire_Row;
      Ends    : Wire_End_Row_Array) return Reading
   with
     Pre => Objects'First = 0;

   function End_Type
     (Pool    : Bytes;
      Types   : Type_Table;
      Pools   : Pool_Table;
      Words   : Word_Table;
      Texts   : Text_Table;
      Objects : Object_Row_Array;
      W       : Wire_Row;
      E       : Wire_End_Row) return U32
   with
     Pre => Objects'First = 0;

end Lw.Wire_Types;
