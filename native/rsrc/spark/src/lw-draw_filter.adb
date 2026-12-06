with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Graph_Ids;  use Lw.Graph_Ids;
with Lw.Geometry;   use Lw.Geometry;

package body Lw.Draw_Filter is

   Ancestor_Limit : constant := 64;
   Cluster_Limit : constant := 8;
   Structure_Limit : constant := 16;
   Shell_Width : constant := 40;
   Shell_Height : constant := 24;
   Escape_Slack : constant := 32;

   function Is_Text_Label_Class (Class : U16) return Boolean is
     (Of_Class (Class, Text_Label) or else Of_Class (Class, Case_Selector_Label));

   function Is_Control_Terminal (Class : U16) return Boolean is
     (Of_Class (Class, Numeric) or else Of_Class (Class, Boolean_Control) or else Of_Class (Class, Enum_Ring)
      or else Of_Class (Class, Path_Control) or else Of_Class (Class, String_Control));

   function Has_Role (Objects : Object_Row_Array; R : Big; Role : Graph_Role) return Boolean is
     (Role_Of (Objects, R) = Code (Role))
   with Pre => Has_Row (Objects, R);

   function Ancestor_Of_Class (Objects : Object_Row_Array; R : Big; Limit : Natural; Class : Graph_Class)
      return Boolean
   with
     Pre => Has_Row (Objects, R)
   is
      P     : Maybe_Row := Parent_Of (Objects, R);
      Depth : Natural := 0;
   begin
      while P /= No_Row and then Depth < Limit loop
         pragma Loop_Invariant (P in 0 .. R - 1);
         pragma Loop_Variant (Increases => Depth);
         if Of_Class (Class_Of (Objects, P), Class) then
            return True;
         end if;
         P := Parent_Of (Objects, P);
         Depth := Depth + 1;
      end loop;
      return False;
   end Ancestor_Of_Class;

   function Under_Constant (Objects : Object_Row_Array; R : Big) return Boolean is
     (Ancestor_Of_Class (Objects, R, Ancestor_Limit, Constant_Node));

   function Under_Control_Terminal (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R)
   is
      P     : Maybe_Row := Parent_Of (Objects, R);
      Depth : Natural := 0;
   begin
      while P /= No_Row and then Depth < Ancestor_Limit loop
         pragma Loop_Invariant (P in 0 .. R - 1);
         pragma Loop_Variant (Increases => Depth);
         if Is_Control_Terminal (Class_Of (Objects, P)) then
            return True;
         end if;
         P := Parent_Of (Objects, P);
         Depth := Depth + 1;
      end loop;
      return False;
   end Under_Control_Terminal;

   function Small_Cluster_Above (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R)
   is
      P     : Maybe_Row := Parent_Of (Objects, R);
      Depth : Natural := 0;
      B     : Maybe_Rect;
   begin
      while P /= No_Row and then Depth < Cluster_Limit loop
         pragma Loop_Invariant (P in 0 .. R - 1);
         pragma Loop_Variant (Increases => Depth);
         if Of_Class (Class_Of (Objects, P), Cluster_Control) then
            B := Bounds_Of (Objects, P);
            if B.Known and then Width (B.Box) <= Shell_Width and then Height (B.Box) <= Shell_Height then
               return True;
            end if;
         end if;
         P := Parent_Of (Objects, P);
         Depth := Depth + 1;
      end loop;
      return False;
   end Small_Cluster_Above;

   function Scaffolding (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R)
   is
      Class : constant U16 := Class_Of (Objects, R);
      P     : constant Maybe_Row := Parent_Of (Objects, R);
   begin
      if Of_Class (Class, Chrome_Part) or else Of_Class (Class, Pane) or else Of_Class (Class, Polymorphic_Selector) then
         return True;
      end if;
      if Of_Class (Class, Connector_Terminal) and then Objects (R).Has_Bounds = 0 then
         return True;
      end if;
      if Of_Class (Class, Io_Name) and then P /= No_Row and then Of_Class (Class_Of (Objects, P), Refnum) then
         return True;
      end if;
      if (Of_Class (Class, Numeric_Display) or else Of_Class (Class, Control_Part)
          or else Of_Class (Class, Terminal_Cluster) or else Of_Class (Class, Item_List))
        and then Under_Control_Terminal (Objects, R)
      then
         return True;
      end if;
      return Small_Cluster_Above (Objects, R);
   end Scaffolding;

   function Outside (B : Rect; X : Rect) return Boolean is
     (B.Right <= X.Left or else B.Left >= X.Right or else B.Bottom <= X.Top or else B.Top >= X.Bottom);

   type Chain is array (0 .. Ancestor_Limit - 1) of Big;

   function Escapes_Constant (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R)
   is
      Links  : Chain := [others => 0];
      N      : Natural := 0;
      P      : Maybe_Row := Parent_Of (Objects, R);
      Under  : Boolean := False;
      Anchor : Maybe_Row := No_Row;
      Box    : Maybe_Rect;
      B      : Maybe_Rect;
   begin
      while P /= No_Row and then N < Ancestor_Limit loop
         pragma Loop_Invariant (P in 0 .. R - 1 and then (for all K in 0 .. N - 1 => Has_Row (Objects, Links (K))));
         pragma Loop_Variant (Increases => N);
         if Of_Class (Class_Of (Objects, P), Constant_Node) then
            Under := True;
            exit;
         end if;
         Links (N) := P;
         N := N + 1;
         P := Parent_Of (Objects, P);
      end loop;
      if not Under then
         return False;
      end if;
      for K in reverse 0 .. N - 1 loop
         B := Bounds_Of (Objects, Links (K));
         if B.Known and then Positive_Box (B.Box) then
            Anchor := Links (K);
            exit;
         end if;
      end loop;
      if Anchor = No_Row then
         return False;
      end if;
      Box := Bounds_Of (Objects, Anchor);
      for K in 0 .. N - 1 loop
         B := Bounds_Of (Objects, Links (K));
         if B.Known and then Positive_Box (B.Box) and then Links (K) /= Anchor and then Outside (B.Box, Box.Box) then
            return True;
         end if;
      end loop;
      if Is_Text_Label_Class (Class_Of (Objects, R)) then
         return False;
      end if;
      B := Bounds_Of (Objects, R);
      return B.Known and then Positive_Box (B.Box) and then Outside (B.Box, Box.Box);
   end Escapes_Constant;

   function Escapes_Structure (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R)
   is
      B     : constant Maybe_Rect := Bounds_Of (Objects, R);
      P     : Maybe_Row := Parent_Of (Objects, R);
      Depth : Natural := 0;
      Box   : Maybe_Rect;
   begin
      if Is_Text_Label_Class (Class_Of (Objects, R)) or else Has_Role (Objects, R, Wire_Role) then
         return False;
      end if;
      if not B.Known or else not Positive_Box (B.Box) then
         return False;
      end if;
      while P /= No_Row and then Depth < Ancestor_Limit loop
         pragma Loop_Invariant (P in 0 .. R - 1);
         pragma Loop_Variant (Increases => Depth);
         if Of_Class (Class_Of (Objects, P), Wire) then
            return False;
         end if;
         if Has_Role (Objects, P, Structure_Role) then
            Box := Bounds_Of (Objects, P);
            if Box.Known and then Positive_Box (Box.Box) then
               return Big (B.Box.Right) <= Big (Box.Box.Left) - Escape_Slack
                 or else Big (B.Box.Left) >= Big (Box.Box.Right) + Escape_Slack
                 or else Big (B.Box.Bottom) <= Big (Box.Box.Top) - Escape_Slack
                 or else Big (B.Box.Top) >= Big (Box.Box.Bottom) + Escape_Slack;
            end if;
         end if;
         P := Parent_Of (Objects, P);
         Depth := Depth + 1;
      end loop;
      return False;
   end Escapes_Structure;

   function Nested_In_Structure (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R)
   is
      P     : Maybe_Row := Parent_Of (Objects, R);
      Depth : Natural := 0;
   begin
      while P /= No_Row and then Depth < Structure_Limit loop
         pragma Loop_Invariant (P in 0 .. R - 1);
         pragma Loop_Variant (Increases => Depth);
         if Has_Role (Objects, P, Structure_Role) and then Parent_Of (Objects, P) /= No_Row then
            return True;
         end if;
         P := Parent_Of (Objects, P);
         Depth := Depth + 1;
      end loop;
      return False;
   end Nested_In_Structure;

   function Drawable (Objects : Object_Row_Array; Hidden : Flag_Array; R : Big) return Boolean is
      B     : constant Maybe_Rect := Bounds_Of (Objects, R);
      Class : constant U16 := Class_Of (Objects, R);
   begin
      if not B.Known or else B.Box.Bottom < B.Box.Top or else B.Box.Right < B.Box.Left then
         return False;
      end if;
      if not Has_Role (Objects, R, Wire_Role) and then not Positive_Box (B.Box) then
         return False;
      end if;
      if Width (B.Box) >= Max_Extent or else Height (B.Box) >= Max_Extent or else Hidden (R) then
         return False;
      end if;
      if Of_Class (Class, Attachment_Arrow)
        and then (B.Box.Left < 0 or else B.Box.Top < 0 or else Nested_In_Structure (Objects, R))
      then
         return False;
      end if;
      if Escapes_Constant (Objects, R) or else Escapes_Structure (Objects, R) then
         return False;
      end if;
      if Is_Text_Label_Class (Class) and then B.Box.Left = 0 and then B.Box.Bottom = 0 then
         return False;
      end if;
      return not Scaffolding (Objects, R);
   end Drawable;

end Lw.Draw_Filter;
