with Lw.Rows;           use Lw.Rows;
with Lw.Catalogue_Data; use Lw.Catalogue_Data;

package Lw.Catalogue with
  Pure,
  Always_Terminates
is

   subtype Catalogue_Table is Table_Id range T_Tag .. T_Enum_Value;

   Pool_Slot : constant := Catalogue_Table'Pos (Catalogue_Table'Last) - Catalogue_Table'Pos (Catalogue_Table'First) + 1;

   function Slot (T : Catalogue_Table) return Big is (Catalogue_Table'Pos (T) - Catalogue_Table'Pos (Catalogue_Table'First));

   function Row_Count (T : Catalogue_Table) return Length is
     (case T is
        when T_Tag                => Tag_Count,
        when T_Class              => Class_Count,
        when T_Attribute          => Attribute_Count,
        when T_Type_Code          => Type_Code_Count,
        when T_Link_Kind          => Link_Kind_Count,
        when T_Refnum_Kind        => Refnum_Kind_Count,
        when T_Measure_Flavour    => Measure_Flavour_Count,
        when T_Primitive          => Primitive_Count,
        when T_Primitive_Terminal => Primitive_Terminal_Count,
        when T_Rule               => Rule_Count,
        when T_Enum_Value         => Enum_Count);

   procedure Counts (Into : in out U32_Array) with
     Pre => Into'First = 0 and then Into'Length > Pool_Slot;

   procedure Fill
     (Tag_Into                : out Tag_Block;
      Class_Into              : out Class_Block;
      Attribute_Into          : out Attribute_Block;
      Type_Code_Into          : out Type_Code_Block;
      Link_Kind_Into          : out Link_Kind_Block;
      Refnum_Kind_Into        : out Refnum_Kind_Block;
      Measure_Flavour_Into    : out Measure_Flavour_Block;
      Primitive_Into          : out Primitive_Block;
      Primitive_Terminal_Into : out Primitive_Terminal_Block;
      Rule_Into               : out Rule_Block;
      Enum_Into               : out Enum_Block);

   procedure Fill_Pool (Pool : in out Pool_Block);

end Lw.Catalogue;
