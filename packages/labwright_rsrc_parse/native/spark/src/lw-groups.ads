with Lw.Consistency;
with Lw.Heap_Rows;
with Lw.Tables;

package Lw.Groups with
  Pure,
  Always_Terminates
is

   use Lw.Heap_Rows;
   use type Lw.Tables.Object_Row;
   use type Lw.Tables.Fp_Graph_Row;

   function Same_But_Refs (Before : Tables.Object_Row; After : Tables.Object_Row) return Boolean is
     (After = (Before with delta Refs_End => After.Refs_End));

   function Objects_Kept (Before : Object_Table; After : Object_Table) return Boolean is
     (Before'Length = After'Length and then (for all Row in After'Range => Same_But_Refs (Before (Row), After (Row))));

   function Same_But_Names (Before : Tables.Fp_Graph_Row; After : Tables.Fp_Graph_Row) return Boolean is
     (After
      = (Before with delta Plot_Names_First => After.Plot_Names_First, Plot_Names_Count => After.Plot_Names_Count));

   function Same_But_Colors (Before : Tables.Fp_Graph_Row; After : Tables.Fp_Graph_Row) return Boolean is
     (After
      = (Before with delta Plot_Colors_First => After.Plot_Colors_First, Plot_Colors_Count => After.Plot_Colors_Count));

   procedure Group_Refs (Objects : in out Object_Table; Source : Ref_Table; Target : in out Ref_Table) with
     Pre  =>
       Source'Length = Target'Length
       and then Source'Length <= U32_Last
       and then Objects'Length <= U32_Last
       and then Consistency.Refs_Owned (Source, Objects'Length),
     Post =>
       Consistency.Refs_Tiled (Objects, Target'Length)
       and then Consistency.Refs_Grouped (Objects, Target)
       and then Consistency.Refs_Owned (Target, Objects'Length)
       and then Objects_Kept (Objects'Old, Objects);

   procedure Links_Kept
     (Before : Object_Table; After : Object_Table; Bounds : Offset; Colors : Offset; Details : Offset)
   with
     Ghost,
     Pre  => Objects_Kept (Before, After) and then Consistency.Rows_Linked (Before, Bounds, Colors, Details),
     Post => Consistency.Rows_Linked (After, Bounds, Colors, Details);

   procedure Group_Plots
     (Graphs       : in out Graph_Table;
      Name_Source  : Plot_Name_Table;
      Names        : in out Plot_Name_Table;
      Color_Source : Plot_Color_Table;
      Colors       : in out Plot_Color_Table;
      Strings      : Offset)
   with
     Pre  =>
       Name_Source'Length = Names'Length
       and then Color_Source'Length = Colors'Length
       and then Names'Length <= U32_Last
       and then Colors'Length <= U32_Last
       and then Graphs'Length <= U32_Last
       and then Consistency.Plot_Names_Owned (Name_Source, Graphs'Length, Strings)
       and then Consistency.Plot_Colors_Owned (Color_Source, Graphs'Length),
     Post =>
       Consistency.Graphs_Tiled (Graphs, Names'Length, Colors'Length)
       and then Consistency.Plot_Names_Grouped (Graphs, Names, Strings)
       and then Consistency.Plot_Colors_Grouped (Graphs, Colors);

end Lw.Groups;
