<?php
function catalogSave(string $action, array $b, array $staff): array {
    allow($staff,['admin']);
    if ($action==='removeProduct') {
        $id=integer($b['id']??null,PHP_INT_MAX);
        if (!query('UPDATE products SET category=NULL WHERE id=? AND category IS NOT NULL',[$id])->rowCount()) fail('El producto ya fue retirado.',409);
        return ['message'=>'Producto retirado de la carta.'];
    }
    if ($action==='removeExtra') {
        $id=integer($b['id']??null,PHP_INT_MAX);
        if (!query("UPDATE burger_addons SET enabled=0 WHERE ingredient_id=? AND kind='Extra' AND enabled=1",[$id])->rowCount()) fail('Este extra ya no está disponible.',409);
        return ['message'=>'Extra retirado. El ingrediente sigue en inventario.'];
    }
    if ($action==='removeStockItem') {
        $id=integer($b['id']??null,PHP_INT_MAX);
        if (!query('SELECT ingredient_id FROM inventory_only WHERE ingredient_id=? AND ingredient_id NOT IN (SELECT ingredient_id FROM archived_ingredients)',[$id])->fetchColumn()) fail('El artículo ya no está en stock general.',409);
        query('INSERT INTO archived_ingredients VALUES(?)',[$id]);
        return ['message'=>'Artículo retirado de stock general.'];
    }
    if ($action==='stockItem') {
        $name=field($b['name']??'',60);
        $unit=field($b['unit']??'',24);
        $stock=integer(($b['stock']??-1)+1,10000)-1;
        $minimum=integer(($b['minimum']??0)+1,10000)-1;
        if (query('SELECT id FROM ingredients WHERE name=? AND id NOT IN (SELECT ingredient_id FROM archived_ingredients)',[$name])->fetchColumn()) fail('Ese nombre ya existe en inventario.',409);
        $id=(int)query('SELECT COALESCE(MAX(id),0)+1 FROM ingredients')->fetchColumn();
        query('INSERT INTO ingredients VALUES(?,?,?,?,?)',[$id,$name,$unit,$stock,$minimum]);
        query('INSERT INTO inventory_only VALUES(?)',[$id]);
        if ($stock) query("INSERT INTO movements(ingredient_id,delta,reason,staff_id,created_at) VALUES(?,?,'Stock inicial',?,NOW())",[$id,$stock,$staff['id']]);
        return ['message'=>'Artículo de inventario registrado.'];
    }
    if ($action==='stockUse') {
        $id=integer($b['id']??null,PHP_INT_MAX);
        $qty=integer($b['qty']??null,9999);
        if (!query('SELECT ingredient_id FROM inventory_only WHERE ingredient_id=? AND ingredient_id NOT IN (SELECT ingredient_id FROM archived_ingredients)',[$id])->fetchColumn()) fail('Selecciona un artículo exclusivo de inventario.');
        if (!query('UPDATE ingredients SET stock=stock-? WHERE id=? AND stock>=?',[$qty,$id,$qty])->rowCount()) fail('La cantidad supera el stock actual.',409);
        query("INSERT INTO movements(ingredient_id,delta,reason,staff_id,created_at) VALUES(?,?,'Uso en local',?,NOW())",[$id,-$qty,$staff['id']]);
        return ['message'=>'Salida registrada.'];
    }
    if ($action==='stockMinimum') {
        $id=integer($b['id']??null,PHP_INT_MAX);
        if (!query('SELECT id FROM ingredients WHERE id=? AND id NOT IN (SELECT ingredient_id FROM archived_ingredients)',[$id])->fetchColumn()) fail('Insumo desconocido.');
        query('UPDATE ingredients SET minimum=? WHERE id=?',[integer(($b['minimum']??-1)+1,10000)-1,$id]);
        return ['message'=>'Mínimo actualizado.'];
    }
    if (in_array($action,['ingredient','removeIngredient'],true) && isset($b['id']) && query('SELECT ingredient_id FROM inventory_only WHERE ingredient_id=?',[$b['id']])->fetchColumn()) fail('Este artículo se administra desde Stock general.');
    if ($action==='removeIngredient') {
        $id=integer($b['id']??null,PHP_INT_MAX);
        if (!query('SELECT id FROM ingredients WHERE id=? AND id NOT IN (SELECT ingredient_id FROM archived_ingredients)',[$id])->fetchColumn()) fail('El insumo ya no está en inventario.',409);
        $linked=query('SELECT p.name FROM products p LEFT JOIN recipes r ON p.id=r.product_id LEFT JOIN product_specs s ON s.product_id=p.id JOIN product_forms t ON t.product_id=p.id WHERE p.category IS NOT NULL AND (r.ingredient_id=? OR s.stock_id=?) AND (t.form<>\'burger\' OR (SELECT COUNT(*) FROM recipes z WHERE z.product_id=p.id)<=1) ORDER BY p.name',[$id,$id])->fetchAll(PDO::FETCH_COLUMN);
        if ($linked) fail('Este insumo es indispensable para: '.implode(', ',array_unique($linked)).'. Cambia primero la receta o conserva su stock por unidad.',409);
        $pending=query("SELECT o.id FROM order_ingredients oi JOIN orders o ON o.id=oi.order_id WHERE ingredient_id=? AND o.status='Pendiente' LIMIT 1",[$id])->fetchColumn();
        if ($pending) fail("El pedido #$pending tiene unidades reservadas. Espera a que pase a preparación o se cancele.",409);
        query('DELETE FROM burger_defaults WHERE ingredient_id=?',[$id]);
        query('DELETE FROM recipes WHERE ingredient_id=?',[$id]);
        query('DELETE FROM menu_options WHERE ingredient_id=?',[$id]);
        query('DELETE FROM burger_addons WHERE ingredient_id=?',[$id]);
        query('INSERT INTO archived_ingredients VALUES(?)',[$id]);
        return ['message'=>'Insumo eliminado del inventario y de extras.'];
    }
    if ($action==='removeCategory') {
        $name=field($b['name']??'',32);
        if (query('SELECT name FROM menu_categories WHERE name=?',[$name])->fetchColumn()===false) fail('La categoría ya no existe.',409);
        $ids=query('SELECT id FROM products WHERE category=? ORDER BY id',[$name])->fetchAll(PDO::FETCH_COLUMN);
        if (array_map('intval',$ids)!==($b['products']??null)) fail('Los productos de esta categoría cambiaron. Revisa la lista y confirma de nuevo.',409);
        if ($ids && ($b['retire_products']??false)===true) {
            query('UPDATE products SET category=NULL WHERE category=?',[$name]);
        } elseif ($ids) {
            $target=field($b['destination']??'',32);
            $target=query('SELECT name FROM menu_categories WHERE name=? AND name<>?',[$target,$name])->fetchColumn();
            if ($target===false) fail('Elige otra categoría existente para conservar los productos.',409);
            query('UPDATE products SET category=? WHERE category=?',[$target,$name]);
        }
        query('DELETE FROM category_types WHERE name=?',[$name]);
        query('DELETE FROM menu_categories WHERE name=?',[$name]);
        return ['message'=>'Categoría eliminada.'];
    }
    if ($action==='category') {
        $name=field($b['name']??'',32);
        if (strcasecmp($name,'Todo')===0) fail('Todo está reservado para el filtro general.');
        $old=$b['old']??null;
        if ($old!==null && !query('SELECT name FROM menu_categories WHERE name=?',[$old])->fetchColumn()) fail('La categoría cambió.',409);
        $existing=query('SELECT name FROM menu_categories WHERE name=?',[$name])->fetchColumn();
        if ($existing!==false && $existing!==$old) fail('Ya existe una categoría con ese nombre.');
        $visible=($b['visible']??true)?1:0;
        if ($old===null) {query('INSERT INTO menu_categories VALUES(?,?)',[$name,$visible]); $form=$b['form']??'unit'; if (!in_array($form,['unit','burger','drink','side'],true)) fail('Tipo desconocido.'); query('INSERT INTO category_types VALUES(?,?)',[$name,$form]);}
        else {
            query('UPDATE menu_categories SET name=?,visible=? WHERE name=?',[$name,$visible,$old]);
            query('UPDATE products SET category=? WHERE category=?',[$name,$old]);
        }
        return ['message'=>'Categoría guardada.'];
    }
    $ingredient=$action==='ingredient';
    $table=$ingredient?'ingredients':'products';
    $editing=isset($b['id']);
    $id=$editing?integer($b['id'],PHP_INT_MAX):(int)query("SELECT COALESCE(MAX(id),0)+1 FROM $table")->fetchColumn();
    if ($editing && !query("SELECT id FROM $table WHERE id=?",[$id])->fetchColumn()) fail('El registro ya no existe.');
    $name=field($b['name']??'',60);
    if ($ingredient) {
        if ($editing && query('SELECT ingredient_id FROM archived_ingredients WHERE ingredient_id=?',[$id])->fetchColumn()) fail('El insumo fue eliminado.',409);
        if (query('SELECT id FROM ingredients WHERE name=? AND id<>? AND id NOT IN (SELECT ingredient_id FROM archived_ingredients)',[$name,$id])->fetchColumn()) fail('Este nombre ya existe en inventario. Edita el insumo o su precio en Extras.',409);
        $unit=field($b['unit']??'',24);
        $min=isset($b['minimum'])?integer($b['minimum']+1,10000)-1:null;
        if ($editing) query('UPDATE ingredients SET name=?,unit=?,minimum=COALESCE(?,minimum) WHERE id=?',[$name,$unit,$min,$id]);
        else query('INSERT INTO ingredients VALUES(?,?,?,?,?)',[$id,$name,$unit,integer(($b['stock']??-1)+1,10000)-1,$min??0]);
        if (isset($b['deduction'])) {
            $value=integer($b['deduction']+1,1000001)-1;
            query('INSERT INTO ingredient_values VALUES(?,?) ON CONFLICT (ingredient_id) DO UPDATE SET cents=EXCLUDED.cents',[$id,$value]);
        }
        $packaged=query('SELECT product_id FROM product_specs WHERE stock_id=?',[$id])->fetchColumn();
        if ($packaged && (isset($b['kind']) || isset($b['as_extra']) || isset($b['all_burgers']))) fail('Este artículo se administra desde Stock.');
        if (array_key_exists('as_extra',$b)) {
            $oldFee=query('SELECT price FROM burger_addons WHERE ingredient_id=?',[$id])->fetchColumn();
            $fee=integer(($b['fee']??($oldFee!==false?$oldFee:($b['deduction']??0)))+1,1000001)-1;
            query("INSERT INTO burger_addons VALUES(?,'Extra',?,?) ON CONFLICT (ingredient_id) DO UPDATE SET price=EXCLUDED.price,enabled=EXCLUDED.enabled",[$id,$fee,$b['as_extra']?1:0]);
        }
        if (array_key_exists('all_burgers',$b)) {
            if ($b['all_burgers']) {
                $added=query('INSERT INTO burger_defaults VALUES(?) ON CONFLICT DO NOTHING',[$id])->rowCount();
                if ($added) query("INSERT INTO recipes SELECT p.id,?,1 FROM products p JOIN product_forms f ON f.product_id=p.id WHERE p.category IS NOT NULL AND f.form='burger' ON CONFLICT DO NOTHING",[$id]);
            } else query('DELETE FROM burger_defaults WHERE ingredient_id=?',[$id]);
        }
        if (isset($b['kind'])) {
            $kind=$b['kind'];
            if (!in_array($kind,['Extra','Crema'],true)) fail('Opción inválida.');
            $fee=$kind==='Crema'?0:integer(($b['fee']??0)+1,1000001)-1;
            query('INSERT INTO burger_addons VALUES(?,?,?,?) ON CONFLICT (ingredient_id) DO UPDATE SET kind=EXCLUDED.kind,price=EXCLUDED.price,enabled=EXCLUDED.enabled',[$id,$kind,$fee,($b['enabled']??true)?1:0]);
        }
        return ['message'=>'Ingrediente guardado.'];
    }
    if ($editing && !query('SELECT id FROM products WHERE id=? AND category IS NOT NULL',[$id])->fetchColumn()) fail('El producto ya fue retirado de la carta.',409);
    $category=$b['category']??'';
    if (!query('SELECT name FROM menu_categories WHERE name=?',[$category])->fetchColumn()) fail('Categoría inválida.');
    $price=integer($b['price']??null,1000000);
    $photo=$b['photo']??'';
    if (!is_string($photo) || strlen($photo)>1400000) fail('La foto supera 1 MB.');
    if (str_starts_with($photo,'data:')) {
        if (!preg_match('~^data:image/(jpeg|png|webp);base64,~',$photo,$match)) fail('Formato de foto inválido.');
        $raw=base64_decode(substr($photo,strlen($match[0])),true);
        $info=$raw===false?false:@getimagesizefromstring($raw);
        if (!$info || $info['mime']!=='image/'.$match[1] || $info[0]*$info[1]>24000000) fail('Imagen inválida.');
    } elseif (!in_array($photo,['','clasica','cheese','papas','limonada'],true) && !(filter_var($photo,FILTER_VALIDATE_URL) && parse_url($photo,PHP_URL_SCHEME)==='https')) fail('Usa una foto JPG, PNG, WebP o un enlace HTTPS.');
    $recipe=$b['recipe']??[]; $options=$b['options']??[];
    $previous=$editing?query('SELECT form FROM product_forms WHERE product_id=?',[$id])->fetchColumn():false;
    $form=$b['form']??($previous?:query('SELECT form FROM category_types WHERE name=?',[$category])->fetchColumn());
    if (!in_array($form,['unit','drink','side','burger'],true) || ($previous && $previous!==$form)) fail('Tipo de producto inválido.');
    $stockId=null; $volume=''; $temperature='Ambas';
    if ($form!=='burger') {
        $spec=query('SELECT * FROM product_specs WHERE product_id=?',[$id])->fetch();
        $stockId=$spec['stock_id']??null;
        $volume=field($b['volume']??'',32,false);
        $temperature=$b['temperature']??'Ambas';
        if (!in_array($temperature,['Ambas','Helada','Sin helar'],true)) fail('Temperatura inválida.');
        if (!$editing) {
            $stockId=(int)query('SELECT COALESCE(MAX(id),0)+1 FROM ingredients')->fetchColumn();
            query("INSERT INTO ingredients VALUES(?,?,'unidades',?,0)",[$stockId,$name,integer(($b['stock']??0)+1,10000)-1]);
        } elseif ($stockId) query('UPDATE ingredients SET name=? WHERE id=?',[$name,$stockId]);
        $recipe=$stockId?[['id'=>$stockId,'qty'=>1]]:query('SELECT ingredient_id id,qty FROM recipes WHERE product_id=?',[$id])->fetchAll();
    }
    if (!is_array($recipe)||!count($recipe)||count($recipe)>100||!is_array($options)||count($options)>100) fail('Revisa la receta.');
    if ($editing) query('UPDATE products SET name=?,category=?,price=?,photo=? WHERE id=?',[$name,$category,$price,$photo,$id]);
    else query('INSERT INTO products VALUES(?,?,?,?,?)',[$id,$name,$category,$price,$photo]);
    query('INSERT INTO product_forms VALUES(?,?) ON CONFLICT (product_id) DO UPDATE SET form=EXCLUDED.form',[$id,$form]);
    query('INSERT INTO product_specs VALUES(?,?,?,?) ON CONFLICT (product_id) DO UPDATE SET volume=EXCLUDED.volume,temperature=EXCLUDED.temperature,stock_id=EXCLUDED.stock_id',[$id,$volume,$temperature,$stockId]);
    query('DELETE FROM recipes WHERE product_id=?',[$id]);
    query('DELETE FROM menu_options WHERE product_id=?',[$id]);
    foreach(array_merge($recipe,$options) as $entry) {
        if (query('SELECT ingredient_id FROM archived_ingredients WHERE ingredient_id=? UNION SELECT ingredient_id FROM inventory_only WHERE ingredient_id=?',[$entry['id'],$entry['id']])->fetchColumn()) fail('El artículo no está disponible para recetas. Revisa la selección.',409);
    }
    if ($form==='burger') foreach($recipe as $r) {
        if (query("SELECT stock_id FROM product_specs WHERE stock_id=? UNION SELECT ingredient_id FROM burger_addons WHERE ingredient_id=? AND kind='Crema'",[$r['id'],$r['id']])->fetchColumn()) fail('La receta solo admite ingredientes de hamburguesa.');
    }
    foreach($recipe as $r) query('INSERT INTO recipes VALUES(?,?,?)',[$id,integer($r['id'],PHP_INT_MAX),integer($r['qty'])]);
    foreach($options as $o) {
        if (!in_array($o['kind'],['Crema','Extra'],true)) fail('Opción inválida.');
        query('INSERT INTO menu_options VALUES(?,?,?,?)',[$id,integer($o['id'],PHP_INT_MAX),$o['kind'],integer($o['price']+1,1000001)-1]);
    }
    return ['message'=>'Producto guardado.'];
}
