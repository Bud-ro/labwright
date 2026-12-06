with Lw.Object_Work; use Lw.Object_Work;

package Lw.Graph_Work with
  Pure,
  Always_Terminates
is

   type Rect is record
      Left   : I32;
      Top    : I32;
      Right  : I32;
      Bottom : I32;
   end record with
     Convention => C;

   type Maybe_Rect is record
      Known : Boolean;
      Box   : Rect;
   end record with
     Convention => C;

   function No_Rect return Maybe_Rect is ((Known => False, Box => (0, 0, 0, 0)));

   type Maybe_Bits is record
      Known : Boolean;
      Bits  : U64;
   end record with
     Convention => C;

   type Facts_Row is record
      Term_Bounds      : Maybe_Rect;
      Term_Bmp         : Optional;
      Prim_Res         : Optional;
      Image_Id         : Optional;
      D_Idx            : Optional;
      Select_Default   : Optional;
      Signal_Kind      : Optional;
      Con_Num          : Optional;
      Std_Min          : Maybe_Bits;
      Std_Max          : Maybe_Bits;
      Wire_Table       : U32;
      Const_Value      : U32;
      Format_Style     : U32;
      First_Shown      : U32;
      Symbol           : U32;
      Library          : U32;
      String_Table     : U32;
      Selector_Ranges  : U32;
      Selector_Strings : U32;
      Ref_First        : U32;
      Ref_End          : U32;
      Range_Of         : U32;
      Has_Type_Desc    : Boolean;
      Seen             : Evidence_Set;
   end record with
     Convention => C;

   function Unknown return Optional is ((Known => False, Value => 0));

   function No_Bits return Maybe_Bits is ((Known => False, Bits => 0));

   function Blank_Facts return Facts_Row is
     ((Term_Bounds => No_Rect, Term_Bmp => Unknown, Prim_Res => Unknown, Image_Id => Unknown, D_Idx => Unknown,
      Select_Default => Unknown, Signal_Kind => Unknown, Con_Num => Unknown, Std_Min => No_Bits, Std_Max => No_Bits,
      Wire_Table => None, Const_Value => None, Format_Style => 0, First_Shown => 0, Symbol => None, Library => None,
      String_Table => None, Selector_Ranges => None, Selector_Strings => None, Ref_First => 0, Ref_End => 0,
      Range_Of => None, Has_Type_Desc => False, Seen => [others => False]));

   type Facts_Array is array (Index range <>) of Facts_Row;

   type Graph_Scope is record
      Stop        : U32;
      Owner       : U32;
      Capture     : Boolean;
      Array_Index : Boolean;
   end record with
     Convention => C;

   type Graph_Scope_Array is array (Index range <>) of Graph_Scope;

end Lw.Graph_Work;
